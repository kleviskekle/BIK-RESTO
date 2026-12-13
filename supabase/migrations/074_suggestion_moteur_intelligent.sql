-- 074 - Moteur de suggestion intelligent multi-critères
-- Remplace suggestion_produits (migration 072) par une version enrichie :
--   Score = co-occurrences×5 + pic horaire×3 + popularité globale×1
--           × boost_resto (cuisine=3.0, grill=2.5, bar=1.5, glacier=1.3, autre=1.0)
-- Priorité absolue : règles manager > score intelligent > repli restaurant
-- Prérequis : migrations 001-073.
-- ---------------------------------------------------------------------------

create or replace function public.suggestion_produits(p_produit_ids jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v          public.utilisateurs%rowtype;
  v_ids      uuid[];
  v_heure    int;   -- heure locale 0-23
  v_dow      int;   -- 0=dim … 6=sam
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);

  if p_produit_ids is null or jsonb_array_length(p_produit_ids) = 0 then
    return null;
  end if;

  v_ids   := array(select jsonb_array_elements_text(p_produit_ids)::uuid);
  v_heure := extract(hour from now() at time zone 'Africa/Douala')::int;
  v_dow   := extract(dow  from now() at time zone 'Africa/Douala')::int;

  with
  -- ── Candidats : en vente, en stock, pas déjà au panier ─────────────────
  candidats as (
    select
      p.id,
      p.nom,
      round(p.prix_vente_cfa)::int as prix,
      a.id    as activite_id,
      a.nom   as activite_nom,
      a.poste as activite_poste,
      p.image_url,
      -- Boost restaurant : priorité forte sur cuisine/grill, moindre sur bar/glacier
      case
        when a.poste = 'cuisine'
          or a.nom ilike '%resta%'
          or a.nom ilike '%plat%'
          or a.nom ilike '%repas%'
          or a.nom ilike '%menu%'
          or a.nom ilike '%maquis%'
          or a.nom ilike '%grillad%'
          or a.nom ilike '%accomp%'
          or a.nom ilike '%formul%'
        then 3.0
        when a.poste = 'grill'  then 2.5
        when a.poste = 'bar'    then 1.5
        when a.poste = 'glacier' then 1.3
        else 1.0
      end as boost_resto
    from public.produits p
    join public.me_activites a on a.id = p.activite_id
    where a.restaurant_id = v.restaurant_id
      and coalesce(p.en_vente, true)
      and p.id <> all(v_ids)
      and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) > 0)
  ),

  -- ── Source 1 : règles manager (priorité absolue) ───────────────────────
  regle_top as (
    select
      c.id, c.nom, c.prix, c.activite_id, c.activite_nom, c.image_url,
      coalesce(nullif(r.libelle,''), 'Proposé avec votre commande') as raison_label,
      r.id                   as regle_id,
      r.commission_percent,
      case when r.commission_montant_cfa > 0 then r.commission_montant_cfa
           else round(c.prix * r.commission_percent / 100)::int
      end                    as commission_montant_cfa
    from public.suggestion_regles r
    join candidats c on c.id = r.produit_suggere_id
    where r.restaurant_id = v.restaurant_id
      and r.actif = true
      and (
        r.produit_declencheur_id = any(v_ids)
        or r.activite_declencheur_id in (
          select p2.activite_id from public.produits p2 where p2.id = any(v_ids)
        )
      )
    order by r.priorite desc, r.commission_percent desc, r.commission_montant_cfa desc
    limit 1
  ),

  -- ── Co-occurrences sur 90 jours ────────────────────────────────────────
  cooccurrences as (
    select lc2.produit_id,
           count(distinct lc1.commande_id)::float as nb_co
    from public.lignes_commande lc1
    join public.lignes_commande lc2
         on  lc1.commande_id = lc2.commande_id
         and lc1.produit_id <> lc2.produit_id
    join public.commandes cmd on cmd.id = lc1.commande_id
    where lc1.produit_id = any(v_ids)
      and lc2.produit_id <> all(v_ids)
      and cmd.restaurant_id = v.restaurant_id
      and cmd.statut <> 'annulee'
      and cmd.created_at > now() - interval '90 days'
    group by lc2.produit_id
  ),

  -- ── Popularité sur la tranche horaire ± 1 h (même type de jour) ───────
  heure_top as (
    select lc.produit_id,
           count(*)::float as nb_heure
    from public.lignes_commande lc
    join public.commandes cmd on cmd.id = lc.commande_id
    where cmd.restaurant_id = v.restaurant_id
      and cmd.statut <> 'annulee'
      and cmd.created_at > now() - interval '90 days'
      and lc.produit_id <> all(v_ids)
      -- même tranche horaire ± 1 h
      and abs(
            extract(hour from cmd.created_at at time zone 'Africa/Douala')::int
            - v_heure
          ) <= 1
      -- même type de jour : semaine (lun-ven) ou week-end (sam-dim)
      and (
        (v_dow between 1 and 5
         and extract(dow from cmd.created_at at time zone 'Africa/Douala') between 1 and 5)
        or
        (v_dow in (0,6)
         and extract(dow from cmd.created_at at time zone 'Africa/Douala') in (0,6))
      )
    group by lc.produit_id
  ),

  -- ── Popularité globale 30 jours ────────────────────────────────────────
  popularite as (
    select lc.produit_id,
           count(*)::float as nb_global
    from public.lignes_commande lc
    join public.commandes cmd on cmd.id = lc.commande_id
    where cmd.restaurant_id = v.restaurant_id
      and cmd.statut <> 'annulee'
      and cmd.created_at > now() - interval '30 days'
      and lc.produit_id <> all(v_ids)
    group by lc.produit_id
  ),

  -- ── Score composite ────────────────────────────────────────────────────
  scored as (
    select
      c.*,
      coalesce(co.nb_co,    0) as nb_co,
      coalesce(ht.nb_heure, 0) as nb_heure,
      coalesce(po.nb_global,0) as nb_global,
      -- co-occ pèse 5×, heure 3×, popularité 1×, le tout × boost resto
      (  coalesce(co.nb_co,    0) * 5.0
       + coalesce(ht.nb_heure, 0) * 3.0
       + coalesce(po.nb_global,0) * 1.0
      ) * c.boost_resto                     as score_total
    from candidats c
    left join cooccurrences co on co.produit_id = c.id
    left join heure_top      ht on ht.produit_id = c.id
    left join popularite     po on po.produit_id = c.id
  ),

  -- ── Meilleur candidat scoré ────────────────────────────────────────────
  best as (
    select
      s.id, s.nom, s.prix, s.activite_id, s.activite_nom, s.image_url,
      s.nb_co, s.nb_heure, s.nb_global, s.boost_resto, s.score_total,
      -- Raison lisible selon la composante dominante du score
      case
        when s.nb_co > 0
         and s.nb_co * 5.0 * s.boost_resto
             >= greatest(s.nb_heure * 3.0, s.nb_global * 1.0) * s.boost_resto
          then case when s.boost_resto >= 2.5
                    then 'Souvent commandé ensemble • Restaurant'
                    else 'Souvent commandé ensemble' end
        when s.nb_heure > 0
         and s.nb_heure * 3.0 >= s.nb_global * 1.0
          then case when s.boost_resto >= 2.5
                    then 'Top des ventes en ce moment • Restaurant'
                    else 'Top des ventes à cette heure' end
        when s.nb_global > 0
          then case when s.boost_resto >= 2.5
                    then 'Article populaire • Restaurant'
                    else 'Article populaire du moment' end
        else 'Recommandé pour votre commande'
      end as raison_label
    from scored s
    where s.score_total > 0 or s.nb_global > 0
    order by s.score_total desc, s.boost_resto desc, s.nb_global desc
    limit 1
  ),

  -- ── Repli absolu : meilleure vente récente de catégorie restaurant ─────
  -- Utilisé uniquement si l'historique est vide (restaurant neuf).
  fallback as (
    select
      c.id, c.nom, c.prix, c.activite_id, c.activite_nom, c.image_url,
      'Recommandé pour votre restaurant' as raison_label
    from candidats c
    where c.boost_resto >= 2.5
    order by c.boost_resto desc, c.prix desc
    limit 1
  )

  select coalesce(
    -- Priorité 1 : règle manager
    (select jsonb_build_object(
       'produit', jsonb_build_object(
         'id',           r.id::text,
         'nom',          r.nom,
         'prix',         r.prix,
         'activite_id',  r.activite_id::text,
         'activite_nom', r.activite_nom,
         'image_url',    r.image_url
       ),
       'raison_label',           r.raison_label,
       'source',                 'regle',
       'regle_id',               r.regle_id::text,
       'commission_percent',     r.commission_percent,
       'commission_montant_cfa', r.commission_montant_cfa
     ) from regle_top r limit 1),

    -- Priorité 2 : score intelligent (co-occ + heure + popularité × boost resto)
    (select jsonb_build_object(
       'produit', jsonb_build_object(
         'id',           b.id::text,
         'nom',          b.nom,
         'prix',         b.prix,
         'activite_id',  b.activite_id::text,
         'activite_nom', b.activite_nom,
         'image_url',    b.image_url
       ),
       'raison_label',           b.raison_label,
       'source',                 'intelligent',
       'regle_id',               null,
       'commission_percent',     0,
       'commission_montant_cfa', 0
     ) from best b limit 1),

    -- Priorité 3 : repli restaurant (historique vide)
    (select jsonb_build_object(
       'produit', jsonb_build_object(
         'id',           f.id::text,
         'nom',          f.nom,
         'prix',         f.prix,
         'activite_id',  f.activite_id::text,
         'activite_nom', f.activite_nom,
         'image_url',    f.image_url
       ),
       'raison_label',           f.raison_label,
       'source',                 'fallback',
       'regle_id',               null,
       'commission_percent',     0,
       'commission_montant_cfa', 0
     ) from fallback f limit 1)
  ) into v_resultat;

  return v_resultat;
end;
$fn$;

-- Droits inchangés (fonction déjà grantée en 072, replace suffit)
revoke execute on function public.suggestion_produits(jsonb) from public, anon;
grant  execute on function public.suggestion_produits(jsonb) to authenticated;

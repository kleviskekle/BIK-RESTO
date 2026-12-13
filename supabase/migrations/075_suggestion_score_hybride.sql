-- 075 - Moteur de suggestion hybride 5 critères + anti-spam côté SQL
-- Remplace suggestion_produits (074) par un scoring normalisé pondéré 100 pts :
--   Co-occurrence 35 % | Pic horaire 25 % | Métier + commission 20 %
--   Stock / charge cuisine 10 % | Ancrage prix 10 %
-- Filtre stock < 3 unités | Anti-gaspillage (stock > 15) | Cuisine saturée (> 15 cmds)
-- Prérequis : migrations 001-074.
-- ---------------------------------------------------------------------------

create or replace function public.suggestion_produits(p_produit_ids jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v                public.utilisateurs%rowtype;
  v_ids            uuid[];
  v_heure          int;   -- heure locale 0-23 (Africa/Douala)
  v_dow            int;   -- 0=dim … 6=sam
  v_panier_total   int;   -- somme prix_vente_cfa des produits au panier
  v_charge_cuisine int;   -- nb commandes actives des 3 dernières heures
  v_resultat       jsonb;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);

  if p_produit_ids is null or jsonb_array_length(p_produit_ids) = 0 then
    return null;
  end if;

  v_ids   := array(select jsonb_array_elements_text(p_produit_ids)::uuid);
  v_heure := extract(hour from now() at time zone 'Africa/Douala')::int;
  v_dow   := extract(dow  from now() at time zone 'Africa/Douala')::int;

  -- Total panier pour l'ancrage prix (critère 5)
  select coalesce(sum(p.prix_vente_cfa), 0)::int
    into v_panier_total
    from public.produits p
    where p.id = any(v_ids);

  -- Charge en cuisine : commandes non finalisées des 3 dernières heures
  select count(*)::int
    into v_charge_cuisine
    from public.commandes cmd
    where cmd.restaurant_id = v.restaurant_id
      and cmd.statut not in ('payee','servie','recuperee','encaissee','annulee')
      and cmd.created_at > now() - interval '3 hours';

  with
  -- ── Candidats : en vente, stock ≥ 3 (si suivi), pas déjà au panier ─────
  candidats as (
    select
      p.id,
      p.nom,
      round(p.prix_vente_cfa)::int    as prix,
      a.id                            as activite_id,
      a.nom                           as activite_nom,
      a.poste                         as activite_poste,
      p.image_url,
      coalesce(p.suivi_stock, false)  as suivi_stock,
      coalesce(p.stock_actuel,  0)    as stock_actuel,
      -- Boost restaurant : priorité forte cuisine/grill
      case
        when a.poste = 'cuisine'
          or a.nom ilike '%resta%' or a.nom ilike '%plat%'
          or a.nom ilike '%repas%' or a.nom ilike '%menu%'
          or a.nom ilike '%maquis%' or a.nom ilike '%grillad%'
          or a.nom ilike '%accomp%' or a.nom ilike '%formul%'
        then 3.0
        when a.poste = 'grill'   then 2.5
        when a.poste = 'bar'     then 1.5
        when a.poste = 'glacier' then 1.3
        else 1.0
      end as boost_resto,
      -- Critère 3 bonus : commission active sur ce produit suggéré
      exists (
        select 1 from public.suggestion_regles sr
        where sr.restaurant_id = v.restaurant_id
          and sr.actif = true
          and sr.produit_suggere_id = p.id
          and (sr.commission_percent > 0 or sr.commission_montant_cfa > 0)
      ) as has_commission
    from public.produits p
    join public.me_activites a on a.id = p.activite_id
    where a.restaurant_id = v.restaurant_id
      and coalesce(p.en_vente, true)
      and p.id <> all(v_ids)
      -- Critère 4 : exclure produits avec stock insuffisant (< 3 unités)
      and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) >= 3)
  ),

  -- ── Priorité absolue : règles manager ─────────────────────────────────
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

  -- ── Critère 1 — Co-occurrences sur 90 jours (Market Basket) ───────────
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

  -- ── Critère 2 — Popularité sur la tranche horaire ± 1 h ───────────────
  heure_top as (
    select lc.produit_id,
           count(*)::float as nb_heure
    from public.lignes_commande lc
    join public.commandes cmd on cmd.id = lc.commande_id
    where cmd.restaurant_id = v.restaurant_id
      and cmd.statut <> 'annulee'
      and cmd.created_at > now() - interval '90 days'
      and lc.produit_id <> all(v_ids)
      and abs(
            extract(hour from cmd.created_at at time zone 'Africa/Douala')::int
            - v_heure
          ) <= 1
      and (
        (v_dow between 1 and 5
         and extract(dow from cmd.created_at at time zone 'Africa/Douala') between 1 and 5)
        or
        (v_dow in (0,6)
         and extract(dow from cmd.created_at at time zone 'Africa/Douala') in (0,6))
      )
    group by lc.produit_id
  ),

  -- ── Scores bruts avant normalisation ──────────────────────────────────
  scored_raw as (
    select
      c.*,
      coalesce(co.nb_co,    0) as nb_co,
      coalesce(ht.nb_heure, 0) as nb_heure,
      -- Critère 5 — Ancrage prix : fitness dans la tranche 20-60 % du panier
      case
        when v_panier_total <= 0 then 0.5           -- neutre si panier vide
        when c.prix between v_panier_total * 0.20
                        and v_panier_total * 0.60   then 1.0
        when c.prix < v_panier_total * 0.20
          then c.prix::float / greatest((v_panier_total * 0.20)::float, 1.0)
        else (v_panier_total * 0.60)::float / greatest(c.prix::float, 1.0)
      end as bonus_prix,
      -- Critère 4 — Stock : bonus anti-gaspillage
      case
        when c.suivi_stock and c.stock_actuel > 15 then 1.0
        when c.suivi_stock and c.stock_actuel >  5 then 0.5
        else 0.3
      end as bonus_stock,
      -- Critère 4 — Charge cuisine : pénalise cuisine si > 15 cmds actives
      case
        when v_charge_cuisine > 15 and c.activite_poste = 'cuisine' then 0.7
        else 1.0
      end as coef_cuisine
    from candidats c
    left join cooccurrences co on co.produit_id = c.id
    left join heure_top      ht on ht.produit_id = c.id
  ),

  -- ── Normalisation + score final pondéré (max ≈ 100) ──────────────────
  scored as (
    select
      r.*,
      -- Critère 1 — Co-occurrence normalisée 0→1 (35 pts)
      coalesce(
        r.nb_co::float / nullif(max(r.nb_co) over (), 0), 0
      ) as score_co,
      -- Critère 2 — Pic horaire normalisé 0→1 (25 pts)
      coalesce(
        r.nb_heure::float / nullif(max(r.nb_heure) over (), 0), 0
      ) as score_heure,
      -- Critère 3 — Métier + commission 0→1 (20 pts)
      least(1.0,
        (r.boost_resto - 1.0) / 2.0
        + case when r.has_commission then 0.3 else 0.0 end
      ) as score_metier
    from scored_raw r
  ),

  -- ── Meilleur candidat scoré ────────────────────────────────────────────
  best as (
    select
      s.id, s.nom, s.prix, s.activite_id, s.activite_nom, s.image_url,
      s.nb_co, s.nb_heure, s.has_commission, s.boost_resto,
      s.suivi_stock, s.stock_actuel,
      s.score_co, s.score_heure, s.score_metier,
      s.bonus_prix, s.bonus_stock, s.coef_cuisine,
      (  coalesce(s.score_co,    0) * 35
       + coalesce(s.score_heure, 0) * 25
       + s.score_metier              * 20
       + s.bonus_stock * s.coef_cuisine * 10
       + s.bonus_prix                * 10
      ) as score_total,
      -- Raison lisible selon le critère dominant
      case
        when coalesce(s.score_co, 0) * 35
             >= greatest(coalesce(s.score_heure, 0) * 25, s.score_metier * 20)
         and coalesce(s.score_co, 0) > 0
          then case when s.boost_resto >= 2.5
                    then 'Souvent commandé ensemble • Restaurant'
                    else 'Souvent commandé ensemble' end
        when coalesce(s.score_heure, 0) * 25 >= s.score_metier * 20
         and coalesce(s.score_heure, 0) > 0
          then case when s.boost_resto >= 2.5
                    then 'Top ventes à cette heure • Restaurant'
                    else 'Populaire à cette heure' end
        when s.has_commission
          then 'Recommandé par votre établissement'
        when s.suivi_stock and s.stock_actuel > 15
          then 'En stock abondant • À découvrir'
        when s.bonus_prix >= 0.9 and v_panier_total > 0
          then 'Complément idéal pour votre commande'
        when s.boost_resto >= 2.5
          then 'Recommandé pour votre restaurant'
        else 'Recommandé pour votre commande'
      end as raison_label
    from scored s
    order by score_total desc, s.boost_resto desc
    limit 1
  ),

  -- ── Repli restaurant (historique vide) ────────────────────────────────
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

    -- Priorité 2 : score hybride 5 critères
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

-- Droits inchangés (replace suffit, grant déjà posé en 072)
revoke execute on function public.suggestion_produits(jsonb) from public, anon;
grant  execute on function public.suggestion_produits(jsonb) to authenticated;

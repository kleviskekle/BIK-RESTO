-- 076 - Apprentissage par conversion + combinés intelligents + stats enrichies
-- Nouveautés par rapport à 075 :
--   • Table suggestion_evenements (affiche / refuse) pour mesurer le taux de conversion réel
--   • RPC enregistrer_evenement_suggestion — appelée par Flutter à chaque ouverture / refus
--   • suggestion_produits : intègre taux_conv + penalite_refus + combo_item
--   • stats_suggestions_manager : ajoute nb_affiches + taux_conversion_percent
-- Prérequis : migrations 001-075.
-- ---------------------------------------------------------------------------

-- ── 1 / Table d'événements de suggestion ────────────────────────────────────

create table if not exists public.suggestion_evenements (
  id            uuid        default gen_random_uuid() primary key,
  restaurant_id uuid        not null references public.restaurants(id) on delete cascade,
  employe_id    uuid        not null references public.utilisateurs(id),
  produit_id    uuid        references public.produits(id) on delete set null,
  regle_id      uuid        references public.suggestion_regles(id) on delete set null,
  type          text        not null check (type in ('affiche','refuse')),
  heure         int         check (heure between 0 and 23),
  dow           int         check (dow between 0 and 6),
  created_at    timestamptz default now()
);

create index if not exists idx_sug_evt_resto_type_cree
  on public.suggestion_evenements (restaurant_id, type, created_at desc);
create index if not exists idx_sug_evt_produit
  on public.suggestion_evenements (produit_id, restaurant_id);

-- ── 2 / RPC : enregistrer un événement suggestion ───────────────────────────

create or replace function public.enregistrer_evenement_suggestion(
  p_type       text,
  p_produit_id uuid,
  p_regle_id   uuid default null
)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);
  if p_type not in ('affiche','refuse') then
    raise exception 'type invalide : %', p_type;
  end if;
  insert into public.suggestion_evenements
    (restaurant_id, employe_id, produit_id, regle_id, type, heure, dow)
  values (
    v.restaurant_id,
    v.id,
    p_produit_id,
    p_regle_id,
    p_type,
    extract(hour from now() at time zone 'Africa/Douala')::int,
    extract(dow  from now() at time zone 'Africa/Douala')::int
  );
end;
$fn$;

revoke execute on function public.enregistrer_evenement_suggestion(text, uuid, uuid) from public, anon;
grant  execute on function public.enregistrer_evenement_suggestion(text, uuid, uuid) to authenticated;

-- ── 3 / suggestion_produits : scoring enrichi (conversion + refus + combo) ──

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
  v_heure          int;
  v_dow            int;
  v_panier_total   int;
  v_charge_cuisine int;
  v_resultat       jsonb;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);

  if p_produit_ids is null or jsonb_array_length(p_produit_ids) = 0 then
    return null;
  end if;

  v_ids   := array(select jsonb_array_elements_text(p_produit_ids)::uuid);
  v_heure := extract(hour from now() at time zone 'Africa/Douala')::int;
  v_dow   := extract(dow  from now() at time zone 'Africa/Douala')::int;

  select coalesce(sum(p.prix_vente_cfa), 0)::int
    into v_panier_total
    from public.produits p where p.id = any(v_ids);

  select count(*)::int
    into v_charge_cuisine
    from public.commandes cmd
    where cmd.restaurant_id = v.restaurant_id
      and cmd.statut not in ('payee','servie','recuperee','encaissee','annulee')
      and cmd.created_at > now() - interval '3 hours';

  with
  -- ── Candidats : en vente, stock ≥ 3 ─────────────────────────────────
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
      and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) >= 3)
  ),

  -- ── Priorité 1 : règles manager ───────────────────────────────────────
  regle_top as (
    select
      c.id, c.nom, c.prix, c.activite_id, c.activite_nom, c.image_url,
      coalesce(nullif(r.libelle,''), 'Proposé avec votre commande') as raison_label,
      r.id as regle_id,
      r.commission_percent,
      case when r.commission_montant_cfa > 0 then r.commission_montant_cfa
           else round(c.prix * r.commission_percent / 100)::int
      end  as commission_montant_cfa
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
    order by r.priorite desc, r.commission_percent desc
    limit 1
  ),

  -- ── Co-occurrences 90 j ───────────────────────────────────────────────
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

  -- ── Popularité horaire ± 1 h ──────────────────────────────────────────
  heure_top as (
    select lc.produit_id,
           count(*)::float as nb_heure
    from public.lignes_commande lc
    join public.commandes cmd on cmd.id = lc.commande_id
    where cmd.restaurant_id = v.restaurant_id
      and cmd.statut <> 'annulee'
      and cmd.created_at > now() - interval '90 days'
      and lc.produit_id <> all(v_ids)
      and abs(extract(hour from cmd.created_at at time zone 'Africa/Douala')::int - v_heure) <= 1
      and (
        (v_dow between 1 and 5
         and extract(dow from cmd.created_at at time zone 'Africa/Douala') between 1 and 5)
        or
        (v_dow in (0,6)
         and extract(dow from cmd.created_at at time zone 'Africa/Douala') in (0,6))
      )
    group by lc.produit_id
  ),

  -- ── Taux de conversion réel (30 j) : acceptées / affichées ───────────
  taux_conv as (
    select
      e.produit_id,
      coalesce(
        count(a.id)::float / nullif(count(*) filter (where e.type = 'affiche'), 0),
        0
      ) as conv_rate
    from public.suggestion_evenements e
    left join public.suggestion_attributions a
           on a.produit_id = e.produit_id
          and a.created_at > now() - interval '30 days'
    where e.restaurant_id = v.restaurant_id
      and e.created_at > now() - interval '30 days'
    group by e.produit_id
  ),

  -- ── Pénalité de refus récent (7 j, même tranche horaire) ─────────────
  penalite_refus as (
    select
      produit_id,
      count(*)::float as nb_refus
    from public.suggestion_evenements
    where restaurant_id = v.restaurant_id
      and type = 'refuse'
      and created_at > now() - interval '7 days'
      and abs(heure - v_heure) <= 1
    group by produit_id
  ),

  -- ── Scores bruts ─────────────────────────────────────────────────────
  scored_raw as (
    select
      c.*,
      coalesce(co.nb_co,    0) as nb_co,
      coalesce(ht.nb_heure, 0) as nb_heure,
      coalesce(tc.conv_rate, 0) as conv_rate,
      coalesce(pr.nb_refus,  0) as nb_refus,
      case
        when v_panier_total <= 0 then 0.5
        when c.prix between v_panier_total * 0.20 and v_panier_total * 0.60 then 1.0
        when c.prix < v_panier_total * 0.20
          then c.prix::float / greatest((v_panier_total * 0.20)::float, 1.0)
        else (v_panier_total * 0.60)::float / greatest(c.prix::float, 1.0)
      end as bonus_prix,
      case
        when c.suivi_stock and c.stock_actuel > 15 then 1.0
        when c.suivi_stock and c.stock_actuel >  5 then 0.5
        else 0.3
      end as bonus_stock,
      case
        when v_charge_cuisine > 15 and c.activite_poste = 'cuisine' then 0.7
        else 1.0
      end as coef_cuisine
    from candidats c
    left join cooccurrences  co on co.produit_id = c.id
    left join heure_top      ht on ht.produit_id = c.id
    left join taux_conv      tc on tc.produit_id = c.id
    left join penalite_refus pr on pr.produit_id = c.id
  ),

  -- ── Normalisation + score pondéré final ──────────────────────────────
  scored as (
    select
      r.*,
      coalesce(r.nb_co::float    / nullif(max(r.nb_co)    over (), 0), 0) as score_co,
      coalesce(r.nb_heure::float / nullif(max(r.nb_heure) over (), 0), 0) as score_heure,
      least(1.0, (r.boost_resto - 1.0) / 2.0
               + case when r.has_commission then 0.3 else 0.0 end) as score_metier
    from scored_raw r
  ),

  -- ── Meilleur candidat ────────────────────────────────────────────────
  best as (
    select
      s.*,
      -- Score pondéré 100 pts × bonus conversion ÷ pénalité refus
      (  coalesce(s.score_co,    0) * 35
       + coalesce(s.score_heure, 0) * 25
       + s.score_metier              * 20
       + s.bonus_stock * s.coef_cuisine * 10
       + s.bonus_prix                * 10
      ) * (1.0 + s.conv_rate)
        / (1.0 + s.nb_refus * 0.1)                    as score_total,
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

  -- ── Combo intelligent : meilleure association du produit best ─────────
  -- Produit fréquemment acheté avec best, différent du panier et du best.
  -- Minimum 5 co-occurrences sur 90 j pour être fiable.
  combo as (
    select
      lc2.produit_id,
      p.nom                        as combo_nom,
      round(p.prix_vente_cfa)::int as combo_prix,
      count(*)                     as nb_co_combo
    from best b
    join public.lignes_commande lc1 on lc1.produit_id = b.id
    join public.lignes_commande lc2
         on  lc2.commande_id = lc1.commande_id
         and lc2.produit_id  <> lc1.produit_id
    join public.commandes cmd on cmd.id = lc1.commande_id
    join public.produits p   on p.id    = lc2.produit_id
    join public.me_activites a on a.id  = p.activite_id
    where lc2.produit_id <> all(v_ids)
      and lc2.produit_id <> b.id
      and cmd.restaurant_id = v.restaurant_id
      and cmd.statut <> 'annulee'
      and cmd.created_at > now() - interval '90 days'
      and coalesce(p.en_vente, true)
      and a.restaurant_id = v.restaurant_id
      and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) >= 3)
    group by lc2.produit_id, p.nom, p.prix_vente_cfa
    having count(*) >= 5
    order by nb_co_combo desc
    limit 1
  ),

  -- ── Repli restaurant ─────────────────────────────────────────────────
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
         'id', r.id::text, 'nom', r.nom, 'prix', r.prix,
         'activite_id', r.activite_id::text, 'activite_nom', r.activite_nom,
         'image_url', r.image_url
       ),
       'raison_label',           r.raison_label,
       'source',                 'regle',
       'regle_id',               r.regle_id::text,
       'commission_percent',     r.commission_percent,
       'commission_montant_cfa', r.commission_montant_cfa,
       'combo_item',             null
     ) from regle_top r limit 1),

    -- Priorité 2 : score hybride 5 critères + conversion + combo
    (select jsonb_build_object(
       'produit', jsonb_build_object(
         'id', b.id::text, 'nom', b.nom, 'prix', b.prix,
         'activite_id', b.activite_id::text, 'activite_nom', b.activite_nom,
         'image_url', b.image_url
       ),
       'raison_label',           b.raison_label,
       'source',                 'intelligent',
       'regle_id',               null,
       'commission_percent',     0,
       'commission_montant_cfa', 0,
       -- Combo item : null si aucun partenaire fréquent trouvé
       'combo_item',             (select jsonb_build_object(
                                    'produit_id', c.produit_id::text,
                                    'nom',        c.combo_nom,
                                    'prix',       c.combo_prix
                                  ) from combo c limit 1)
     ) from best b limit 1),

    -- Priorité 3 : repli restaurant
    (select jsonb_build_object(
       'produit', jsonb_build_object(
         'id', f.id::text, 'nom', f.nom, 'prix', f.prix,
         'activite_id', f.activite_id::text, 'activite_nom', f.activite_nom,
         'image_url', f.image_url
       ),
       'raison_label',           f.raison_label,
       'source',                 'fallback',
       'regle_id',               null,
       'commission_percent',     0,
       'commission_montant_cfa', 0,
       'combo_item',             null
     ) from fallback f limit 1)
  ) into v_resultat;

  return v_resultat;
end;
$fn$;

revoke execute on function public.suggestion_produits(jsonb) from public, anon;
grant  execute on function public.suggestion_produits(jsonb) to authenticated;

-- ── 4 / stats_suggestions_manager enrichies ──────────────────────────────────

create or replace function public.stats_suggestions_manager()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  v_result jsonb;
begin
  v := public.exiger_employe(array['manager','admin']);

  with
  totaux as (
    select
      count(*)::int                                                as nb_sugg,
      coalesce(sum(a.prix_vente_cfa), 0)::int                     as total_ventes,
      coalesce(sum(a.commission_montant_cfa), 0)::int             as total_comm,
      coalesce(sum(case when wt.id is not null
                        then a.commission_montant_cfa end), 0)::int as comm_cred
    from public.suggestion_attributions a
    join public.commandes cmd on cmd.id = a.commande_id
    left join public.wallet_transactions wt
           on wt.commande_id = a.commande_id
          and wt.employe_id  = a.employe_id
          and wt.type        = 'commission'
    where cmd.restaurant_id = v.restaurant_id
      and cmd.created_at    > now() - interval '30 days'
  ),
  affiches as (
    select coalesce(count(*), 0)::int as nb
    from public.suggestion_evenements
    where restaurant_id = v.restaurant_id
      and type          = 'affiche'
      and created_at    > now() - interval '30 days'
  ),
  performers as (
    select
      u.id   as employe_id,
      u.nom  as employe_nom,
      count(*)::int                               as nb_ventes,
      coalesce(sum(a.prix_vente_cfa), 0)::int     as ventes_cfa,
      coalesce(sum(a.commission_montant_cfa), 0)::int as commissions_cfa
    from public.suggestion_attributions a
    join public.commandes cmd on cmd.id  = a.commande_id
    join public.utilisateurs u on u.id  = a.employe_id
    where cmd.restaurant_id = v.restaurant_id
      and cmd.created_at    > now() - interval '30 days'
    group by u.id, u.nom
    order by nb_ventes desc
    limit 10
  )
  select jsonb_build_object(
    'nb_suggestions',           t.nb_sugg,
    'total_ventes_cfa',         t.total_ventes,
    'total_commissions_cfa',    t.total_comm,
    'commissions_creditees_cfa', t.comm_cred,
    'nb_affiches',              a.nb,
    'taux_conversion_percent',  case when a.nb > 0
                                     then (t.nb_sugg * 100 / a.nb)
                                     else 0 end,
    'top_performers',           coalesce(
      (select jsonb_agg(jsonb_build_object(
         'employe_id',      p.employe_id,
         'employe_nom',     p.employe_nom,
         'nb_ventes',       p.nb_ventes,
         'ventes_cfa',      p.ventes_cfa,
         'commissions_cfa', p.commissions_cfa
       ) order by p.nb_ventes desc)
       from performers p),
      '[]'::jsonb)
  )
  into v_result
  from totaux t, affiches a;

  return v_result;
end;
$fn$;

revoke execute on function public.stats_suggestions_manager() from public, anon;
grant  execute on function public.stats_suggestions_manager() to authenticated;

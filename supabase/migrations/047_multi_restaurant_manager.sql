-- 047 - Multi-restaurant pour manager
-- Permet à un manager d'accéder à plusieurs établissements via
-- un tableau de bord sélectif. L'admin peut accorder/révoquer les accès.
-- Toutes les fonctions analytiques reçoivent désormais p_restaurant_id uuid DEFAULT NULL :
--   NULL  => l'établissement propre de l'utilisateur (comportement d'avant)
--   valeur => l'établissement demandé (vérifié que l'utilisateur y a accès)

begin;

-- ── Table des accès multi-restaurant ─────────────────────────────────────────

create table if not exists public.acces_restaurants (
  id             uuid primary key default gen_random_uuid(),
  utilisateur_id uuid not null references public.utilisateurs(id) on delete cascade,
  restaurant_id  uuid not null references public.restaurants(id)  on delete cascade,
  cree_le        timestamptz not null default now(),
  unique (utilisateur_id, restaurant_id)
);

alter table public.acces_restaurants enable row level security;

-- Un manager peut lire ses propres accès ; les admins les gèrent.
create policy acces_lecture on public.acces_restaurants
  for select using (utilisateur_id = (select public.utilisateur_courant()));

-- ── Fonction utilitaire : liste des restaurant_id accessibles ─────────────────

create or replace function public.mes_restaurants_ids()
returns setof uuid
language sql stable security definer set search_path = public as $$
  -- L'établissement propre de l'utilisateur connecté
  select restaurant_id from public.utilisateurs
  where id = public.utilisateur_courant()
  union
  -- Les accès supplémentaires accordés par l'admin
  select restaurant_id from public.acces_restaurants
  where utilisateur_id = public.utilisateur_courant();
$$;

revoke execute on function public.mes_restaurants_ids() from public, anon;
grant  execute on function public.mes_restaurants_ids() to   authenticated;

-- ── RPC : liste des restaurants accessibles (pour le switcher Flutter) ────────

create or replace function public.mes_restaurants_accessibles()
returns jsonb
language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'nom', r.nom) order by r.nom)
    from public.restaurants r
    where r.id in (select public.mes_restaurants_ids())
  ), '[]'::jsonb);
end;
$fn$;

revoke execute on function public.mes_restaurants_accessibles() from public, anon;
grant  execute on function public.mes_restaurants_accessibles() to   authenticated;

-- ── RPC admin : accorder / révoquer l'accès ───────────────────────────────────

create or replace function public.accorder_acces_restaurant(
  p_utilisateur_id uuid,
  p_restaurant_id  uuid
) returns void
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['admin']);
  insert into public.acces_restaurants (utilisateur_id, restaurant_id)
  values (p_utilisateur_id, p_restaurant_id)
  on conflict do nothing;
end;
$fn$;

create or replace function public.revoquer_acces_restaurant(
  p_utilisateur_id uuid,
  p_restaurant_id  uuid
) returns void
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['admin']);
  delete from public.acces_restaurants
  where utilisateur_id = p_utilisateur_id and restaurant_id = p_restaurant_id;
end;
$fn$;

revoke execute on function public.accorder_acces_restaurant(uuid,uuid) from public, anon;
revoke execute on function public.revoquer_acces_restaurant(uuid,uuid)  from public, anon;
grant  execute on function public.accorder_acces_restaurant(uuid,uuid) to authenticated;
grant  execute on function public.revoquer_acces_restaurant(uuid,uuid)  to authenticated;

-- ── tableau_bord_jour(p_restaurant_id uuid DEFAULT NULL) ─────────────────────

create or replace function public.tableau_bord_jour(
  p_restaurant_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_debut  timestamptz := date_trunc('day', now());
  v_resultat jsonb;
begin
  v         := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := coalesce(p_restaurant_id, v.restaurant_id);

  -- Vérifier que l'utilisateur a accès à cet établissement
  if v_rest_id <> v.restaurant_id then
    if not exists (
      select 1 from public.acces_restaurants
      where utilisateur_id = v.id and restaurant_id = v_rest_id
    ) and v.role <> 'admin' then
      raise exception 'Accès refusé à cet établissement';
    end if;
  end if;

  with
  jour as (
    select c.* from public.commandes c
    where c.restaurant_id = v_rest_id and c.created_at >= v_debut
  ),
  enc as (
    select c.* from public.commandes c
    where c.restaurant_id = v_rest_id
    and c.encaisse_le >= v_debut
    and c.statut <> 'annulee'
  ),
  attente as (
    select c.* from public.commandes c
    where c.restaurant_id = v_rest_id
    and c.encaisse_le is null
    and c.statut <> 'annulee'
  )
  select jsonb_build_object(
    'ca_encaisse', round(coalesce((select sum(total_cfa) from enc), 0))::bigint,
    'nb_encaissees', (select count(*) from enc),
    'nb_commandes', (select count(*) from jour where statut <> 'annulee'),
    'nb_en_cuisine', (select count(*) from jour where statut in ('en_attente', 'en_cuisine')),
    'nb_annulees', (select count(*) from jour where statut = 'annulee'),
    'montant_annule', round(coalesce((select sum(total_cfa) from jour where statut = 'annulee'), 0))::bigint,
    'nb_a_encaisser', (select count(*) from attente),
    'montant_a_encaisser', round(coalesce((select sum(total_cfa) from attente), 0))::bigint,
    'par_activite', coalesce((
      select jsonb_agg(jsonb_build_object('activite', a.nom, 'montant', round(coalesce(t.m, 0))::bigint)
                       order by coalesce(t.m, 0) desc, a.nom)
      from public.me_activites a
      left join (
        select p.activite_id, sum(lc.quantite * lc.prix_unitaire_cfa) as m
        from enc
        join public.lignes_commande lc on lc.commande_id = enc.id
        join public.produits p on p.id = lc.produit_id
        group by p.activite_id
      ) t on t.activite_id = a.id
      where a.restaurant_id = v_rest_id
    ), '[]'::jsonb),
    'par_mode', coalesce((
      select jsonb_agg(jsonb_build_object('mode', t.mode_paiement, 'montant', round(t.m)::bigint, 'nombre', t.n)
                       order by t.m desc)
      from (
        select enc.mode_paiement, sum(enc.total_cfa) as m, count(*) as n
        from enc group by enc.mode_paiement
      ) t
    ), '[]'::jsonb),
    'par_serveuse', coalesce((
      select jsonb_agg(jsonb_build_object('serveuse', t.nom, 'montant', round(t.m)::bigint, 'nombre', t.n)
                       order by t.m desc)
      from (
        select coalesce(u.nom, '?') as nom, sum(enc.total_cfa) as m, count(*) as n
        from enc left join public.utilisateurs u on u.id = enc.cree_par_id
        group by u.nom
      ) t
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

revoke execute on function public.tableau_bord_jour(uuid) from public, anon;
grant  execute on function public.tableau_bord_jour(uuid) to   authenticated;

-- ── stats_financieres_periodes(p_restaurant_id uuid DEFAULT NULL) ─────────────

create or replace function public.stats_financieres_periodes(
  p_restaurant_id uuid default null
)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_now         timestamptz := now();
  v_debut_jour  timestamptz := date_trunc('day',   v_now at time zone 'UTC');
  v_debut_mois  timestamptz := date_trunc('month', v_now);
  v_debut_annee timestamptz := date_trunc('year',  v_now);
  v_rest_id     uuid;
  v_res jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);
  v_rest_id := coalesce(p_restaurant_id, public.restaurant_courant());

  select jsonb_build_object(
    'ca_jour', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_jour
    ), 0)::bigint,
    'ca_mois', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_mois
    ), 0)::bigint,
    'ca_annee', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_annee
    ), 0)::bigint,
    'benefice_jour', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_jour
    ), 0)::bigint,
    'benefice_mois', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_mois
    ), 0)::bigint,
    'benefice_annee', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_annee
    ), 0)::bigint,
    'achats_jour', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = v_rest_id
        and  achete_le >= v_debut_jour
    ), 0)::bigint,
    'achats_mois', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = v_rest_id
        and  achete_le >= v_debut_mois
    ), 0)::bigint,
    'achats_annee', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = v_rest_id
        and  achete_le >= v_debut_annee
    ), 0)::bigint
  ) into v_res;

  return v_res;
end;
$fn$;

revoke execute on function public.stats_financieres_periodes(uuid) from public, anon;
grant  execute on function public.stats_financieres_periodes(uuid) to   authenticated;

-- ── tendances_30j(p_restaurant_id uuid DEFAULT NULL) ─────────────────────────

create or replace function public.tendances_30j(
  p_restaurant_id uuid default null
)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v_rest_id uuid;
begin
  perform public.exiger_employe(array['manager', 'admin']);
  v_rest_id := coalesce(p_restaurant_id, public.restaurant_courant());

  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'jour',     to_char(s.jour, 'YYYY-MM-DD'),
        'ca',       coalesce(ca.v,  0),
        'achats',   coalesce(ach.v, 0),
        'benefice', coalesce(ben.v, 0)
      )
      order by s.jour
    )
    from generate_series(
      current_date - 29, current_date, '1 day'::interval
    ) s(jour)
    left join lateral (
      select sum(lc.prix_unitaire_cfa * lc.quantite) as v
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at::date = s.jour
    ) ca  on true
    left join lateral (
      select sum(montant) as v
      from   public.achats
      where  restaurant_id = v_rest_id
        and  achete_le::date = s.jour
    ) ach on true
    left join lateral (
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite) as v
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at::date = s.jour
    ) ben on true
  ), '[]'::jsonb);
end;
$fn$;

revoke execute on function public.tendances_30j(uuid) from public, anon;
grant  execute on function public.tendances_30j(uuid) to   authenticated;

commit;

-- ─────────────────────────────────────────────────────────────────────────────
-- Migration 065 — Historique des ventes par granularité temporelle
--
-- manager_ventes_historique(p_granularite, p_annee)
--   Agrège commandes encaissées + achats pour chaque période de l'année.
--   p_granularite : 'jour' | 'semaine' | 'mois' | 'trimestre' | 'annee'
--   p_annee       : année civile (ex. 2025) ; pour 'annee', retourne 5 ans
--
-- Retourne : jsonb array de
--   { label, date_debut, ventes, achats, marge, nb_commandes }
-- ─────────────────────────────────────────────────────────────────────────────

begin;

create or replace function public.manager_ventes_historique(
  p_granularite text default 'jour',
  p_annee       int  default null   -- null → année courante
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_annee   int  := coalesce(p_annee, extract(year from now())::int);
  v_result  jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.restaurant_courant();

  -- ── Jour ─────────────────────────────────────────────────────────────────
  if p_granularite = 'jour' then
    select coalesce(jsonb_agg(row order by row.date_debut desc), '[]'::jsonb)
    into v_result
    from (
      select
        to_char(g.d, 'DD/MM/YYYY')                                       as label,
        g.d::text                                                         as date_debut,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint      as ventes,
        coalesce((
          select sum(a.montant) from public.achats a
          where a.restaurant_id = v_rest_id and a.achete_le = g.d
        ), 0)::bigint                                                     as achats,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint
          - coalesce((
              select sum(a.montant) from public.achats a
              where a.restaurant_id = v_rest_id and a.achete_le = g.d
            ), 0)::bigint                                                 as marge,
        count(distinct c.id)::int                                         as nb_commandes
      from generate_series(
        (v_annee || '-01-01')::date,
        least((v_annee || '-12-31')::date, current_date),
        '1 day'::interval
      ) g(d)
      left join public.commandes c
             on c.restaurant_id = v_rest_id
            and c.statut = 'encaissee'
            and c.created_at::date = g.d
      left join public.lignes_commande lc on lc.commande_id = c.id
      group by g.d
    ) row;

  -- ── Semaine ───────────────────────────────────────────────────────────────
  elsif p_granularite = 'semaine' then
    select coalesce(jsonb_agg(row order by row.date_debut desc), '[]'::jsonb)
    into v_result
    from (
      select
        'S' || to_char(g.lundi, 'IW') || ' (' || to_char(g.lundi, 'DD/MM') || ')'  as label,
        g.lundi::text                                                                as date_debut,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint                as ventes,
        coalesce((
          select sum(a.montant) from public.achats a
          where a.restaurant_id = v_rest_id
            and a.achete_le >= g.lundi and a.achete_le < g.lundi + 7
        ), 0)::bigint                                                               as achats,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint
          - coalesce((
              select sum(a.montant) from public.achats a
              where a.restaurant_id = v_rest_id
                and a.achete_le >= g.lundi and a.achete_le < g.lundi + 7
            ), 0)::bigint                                                           as marge,
        count(distinct c.id)::int                                                   as nb_commandes
      from (
        -- Une ligne par lundi de l'année (semaines ISO)
        select distinct date_trunc('week', d)::date as lundi
        from generate_series(
          (v_annee || '-01-01')::date,
          least((v_annee || '-12-31')::date, current_date),
          '1 day'::interval
        ) d
      ) g
      left join public.commandes c
             on c.restaurant_id = v_rest_id
            and c.statut = 'encaissee'
            and c.created_at::date >= g.lundi
            and c.created_at::date <  g.lundi + 7
      left join public.lignes_commande lc on lc.commande_id = c.id
      group by g.lundi
    ) row;

  -- ── Mois ──────────────────────────────────────────────────────────────────
  elsif p_granularite = 'mois' then
    select coalesce(jsonb_agg(row order by row.date_debut desc), '[]'::jsonb)
    into v_result
    from (
      select
        initcap(to_char(g.m, 'TMMonth YYYY'))                             as label,
        g.m::text                                                         as date_debut,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint      as ventes,
        coalesce((
          select sum(a.montant) from public.achats a
          where a.restaurant_id = v_rest_id
            and date_trunc('month', a.achete_le::timestamp) = g.m
        ), 0)::bigint                                                     as achats,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint
          - coalesce((
              select sum(a.montant) from public.achats a
              where a.restaurant_id = v_rest_id
                and date_trunc('month', a.achete_le::timestamp) = g.m
            ), 0)::bigint                                                 as marge,
        count(distinct c.id)::int                                         as nb_commandes
      from generate_series(
        (v_annee || '-01-01')::date,
        least((v_annee || '-12-01')::date, date_trunc('month', current_date)::date),
        '1 month'::interval
      ) g(m)
      left join public.commandes c
             on c.restaurant_id = v_rest_id
            and c.statut = 'encaissee'
            and date_trunc('month', c.created_at) = g.m
      left join public.lignes_commande lc on lc.commande_id = c.id
      group by g.m
    ) row;

  -- ── Trimestre ─────────────────────────────────────────────────────────────
  elsif p_granularite = 'trimestre' then
    select coalesce(jsonb_agg(row order by row.date_debut desc), '[]'::jsonb)
    into v_result
    from (
      select
        'T' || ((extract(month from g.t)::int + 2) / 3)::int || ' ' || v_annee  as label,
        g.t::text                                                                 as date_debut,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint             as ventes,
        coalesce((
          select sum(a.montant) from public.achats a
          where a.restaurant_id = v_rest_id
            and date_trunc('quarter', a.achete_le::timestamp) = g.t
        ), 0)::bigint                                                            as achats,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint
          - coalesce((
              select sum(a.montant) from public.achats a
              where a.restaurant_id = v_rest_id
                and date_trunc('quarter', a.achete_le::timestamp) = g.t
            ), 0)::bigint                                                        as marge,
        count(distinct c.id)::int                                                as nb_commandes
      from generate_series(
        (v_annee || '-01-01')::date,
        least((v_annee || '-10-01')::date, date_trunc('quarter', current_date)::date),
        '3 months'::interval
      ) g(t)
      left join public.commandes c
             on c.restaurant_id = v_rest_id
            and c.statut = 'encaissee'
            and date_trunc('quarter', c.created_at) = g.t
      left join public.lignes_commande lc on lc.commande_id = c.id
      group by g.t
    ) row;

  -- ── Année ─────────────────────────────────────────────────────────────────
  else  -- 'annee' (et tout autre valeur par défaut)
    select coalesce(jsonb_agg(row order by row.date_debut desc), '[]'::jsonb)
    into v_result
    from (
      select
        to_char(g.a, 'YYYY')                                              as label,
        g.a::text                                                         as date_debut,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint      as ventes,
        coalesce((
          select sum(a.montant) from public.achats a
          where a.restaurant_id = v_rest_id
            and extract(year from a.achete_le::timestamp)::int = extract(year from g.a)::int
        ), 0)::bigint                                                     as achats,
        coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint
          - coalesce((
              select sum(a.montant) from public.achats a
              where a.restaurant_id = v_rest_id
                and extract(year from a.achete_le::timestamp)::int = extract(year from g.a)::int
            ), 0)::bigint                                                 as marge,
        count(distinct c.id)::int                                         as nb_commandes
      from generate_series(
        ((v_annee - 4) || '-01-01')::date,
        (v_annee || '-01-01')::date,
        '1 year'::interval
      ) g(a)
      left join public.commandes c
             on c.restaurant_id = v_rest_id
            and c.statut = 'encaissee'
            and date_trunc('year', c.created_at) = g.a
      left join public.lignes_commande lc on lc.commande_id = c.id
      group by g.a
    ) row;
  end if;

  return v_result;
end;
$fn$;

revoke execute on function public.manager_ventes_historique(text, int) from public, anon;
grant  execute on function public.manager_ventes_historique(text, int) to   authenticated;

commit;

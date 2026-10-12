-- ─────────────────────────────────────────────────────────────────────────────
-- Migration 065 — Historique des ventes par granularité temporelle (v3)
--
-- manager_ventes_historique(p_granularite, p_annee)
--   Agrège ventes + achats avec LATERAL JOINS indépendants (aucune interférence).
--   p_granularite : 'jour' | 'semaine' | 'mois' | 'trimestre' | 'annee'
--   p_annee       : année civile (null → courante) ; 'annee' retourne 5 ans.
--
-- Fix v3 : achete_le::date pour timestamptz ; lateral joins séparés.
-- ─────────────────────────────────────────────────────────────────────────────

begin;

create or replace function public.manager_ventes_historique(
  p_granularite text default 'jour',
  p_annee       int  default null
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
  v_annee   int := coalesce(p_annee, extract(year from now())::int);
  v_result  jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.restaurant_courant();

  -- ── Jour ─────────────────────────────────────────────────────────────────
  if p_granularite = 'jour' then

    select coalesce(jsonb_agg(
      jsonb_build_object(
        'label',        to_char(g.d, 'DD/MM/YYYY'),
        'date_debut',   g.d::text,
        'ventes',       v.total,
        'achats',       a.total,
        'marge',        v.total - a.total,
        'nb_commandes', v.nb
      ) order by g.d desc
    ), '[]'::jsonb)
    into v_result
    from generate_series(
      (v_annee || '-01-01')::date,
      least((v_annee || '-12-31')::date, current_date),
      '1 day'::interval
    ) g(d)
    left join lateral (
      select coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint as total,
             count(distinct c.id)::int                                     as nb
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut        <> 'annulee'
        and  c.created_at::date = g.d
    ) v on true
    left join lateral (
      select coalesce(sum(a.montant), 0)::bigint as total
      from   public.achats a
      where  a.restaurant_id = v_rest_id
        and  a.achete_le::date = g.d
    ) a on true;

  -- ── Semaine ───────────────────────────────────────────────────────────────
  elsif p_granularite = 'semaine' then

    select coalesce(jsonb_agg(
      jsonb_build_object(
        'label',        'S' || to_char(w.lundi, 'IW') || ' (' || to_char(w.lundi, 'DD/MM') || ')',
        'date_debut',   w.lundi::text,
        'ventes',       v.total,
        'achats',       a.total,
        'marge',        v.total - a.total,
        'nb_commandes', v.nb
      ) order by w.lundi desc
    ), '[]'::jsonb)
    into v_result
    from (
      select distinct date_trunc('week', d)::date as lundi
      from generate_series(
        (v_annee || '-01-01')::date,
        least((v_annee || '-12-31')::date, current_date),
        '1 day'::interval
      ) d
    ) w
    left join lateral (
      select coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint as total,
             count(distinct c.id)::int                                     as nb
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id  = v_rest_id
        and  c.statut         <> 'annulee'
        and  c.created_at::date >= w.lundi
        and  c.created_at::date <  w.lundi + 7
    ) v on true
    left join lateral (
      select coalesce(sum(a.montant), 0)::bigint as total
      from   public.achats a
      where  a.restaurant_id  = v_rest_id
        and  a.achete_le::date >= w.lundi
        and  a.achete_le::date <  w.lundi + 7
    ) a on true;

  -- ── Mois ──────────────────────────────────────────────────────────────────
  elsif p_granularite = 'mois' then

    select coalesce(jsonb_agg(
      jsonb_build_object(
        'label',        initcap(to_char(m.debut, 'TMMonth YYYY')),
        'date_debut',   m.debut::text,
        'ventes',       v.total,
        'achats',       a.total,
        'marge',        v.total - a.total,
        'nb_commandes', v.nb
      ) order by m.debut desc
    ), '[]'::jsonb)
    into v_result
    from generate_series(
      (v_annee || '-01-01')::date,
      least((v_annee || '-12-01')::date, date_trunc('month', current_date)::date),
      '1 month'::interval
    ) m(debut)
    left join lateral (
      select coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint as total,
             count(distinct c.id)::int                                     as nb
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut        <> 'annulee'
        and  date_trunc('month', c.created_at)::date = m.debut
    ) v on true
    left join lateral (
      select coalesce(sum(a.montant), 0)::bigint as total
      from   public.achats a
      where  a.restaurant_id = v_rest_id
        and  date_trunc('month', a.achete_le)::date = m.debut
    ) a on true;

  -- ── Trimestre ─────────────────────────────────────────────────────────────
  elsif p_granularite = 'trimestre' then

    select coalesce(jsonb_agg(
      jsonb_build_object(
        'label',        'T' || ((extract(month from t.debut)::int + 2) / 3)::int || ' ' || v_annee,
        'date_debut',   t.debut::text,
        'ventes',       v.total,
        'achats',       a.total,
        'marge',        v.total - a.total,
        'nb_commandes', v.nb
      ) order by t.debut desc
    ), '[]'::jsonb)
    into v_result
    from generate_series(
      (v_annee || '-01-01')::date,
      least((v_annee || '-10-01')::date, date_trunc('quarter', current_date)::date),
      '3 months'::interval
    ) t(debut)
    left join lateral (
      select coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint as total,
             count(distinct c.id)::int                                     as nb
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut        <> 'annulee'
        and  date_trunc('quarter', c.created_at)::date = t.debut
    ) v on true
    left join lateral (
      select coalesce(sum(a.montant), 0)::bigint as total
      from   public.achats a
      where  a.restaurant_id = v_rest_id
        and  date_trunc('quarter', a.achete_le)::date = t.debut
    ) a on true;

  -- ── Année (5 dernières années) ────────────────────────────────────────────
  else

    select coalesce(jsonb_agg(
      jsonb_build_object(
        'label',        to_char(y.debut, 'YYYY'),
        'date_debut',   y.debut::text,
        'ventes',       v.total,
        'achats',       a.total,
        'marge',        v.total - a.total,
        'nb_commandes', v.nb
      ) order by y.debut desc
    ), '[]'::jsonb)
    into v_result
    from generate_series(
      ((v_annee - 4) || '-01-01')::date,
      (v_annee       || '-01-01')::date,
      '1 year'::interval
    ) y(debut)
    left join lateral (
      select coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)::bigint as total,
             count(distinct c.id)::int                                     as nb
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut        <> 'annulee'
        and  date_trunc('year', c.created_at)::date = y.debut
    ) v on true
    left join lateral (
      select coalesce(sum(a.montant), 0)::bigint as total
      from   public.achats a
      where  a.restaurant_id = v_rest_id
        and  date_trunc('year', a.achete_le)::date = y.debut
    ) a on true;

  end if;

  return v_result;
end;
$fn$;

revoke execute on function public.manager_ventes_historique(text, int) from public, anon;
grant  execute on function public.manager_ventes_historique(text, int) to   authenticated;

commit;

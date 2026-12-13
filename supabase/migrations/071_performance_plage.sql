-- 071 - Performance sur plage de dates explicite
-- Nouvelle fonction admin_performance_plage pour les periodes longues (> 365 j),
-- les plages libres et les comparaisons personnalisees.
-- Prerequis : migration 009.
-- -----------------------------------------------------------------------------

create or replace function public.admin_performance_plage(
  p_restaurant_id uuid,
  p_debut         date,
  p_fin           date,
  p_debut_comp    date default null,
  p_fin_comp      date default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v            public.utilisateurs%rowtype;
  v_jours      int  := p_fin - p_debut + 1;
  v_debut_comp date := coalesce(p_debut_comp, p_debut - v_jours);
  v_fin_comp   date := coalesce(p_fin_comp,   p_debut - 1);
  v_resultat   jsonb;
begin
  v := public.exiger_employe(array['admin']);

  with
  restos as (
    select public.restaurants_vises(p_restaurant_id) as id
  ),
  -- Toutes les ventes sur la plage combinee (comp + principale) en un seul scan
  ventes as (
    select lower(a.nom) as cle,
           (c.created_at at time zone 'UTC')::date as jour,
           lc.quantite as q,
           lc.quantite * lc.prix_unitaire_cfa as m
    from public.lignes_commande lc
    join public.commandes c   on c.id = lc.commande_id
    join public.produits p    on p.id = lc.produit_id
    join public.me_activites a on a.id = p.activite_id
    where c.restaurant_id in (select id from restos)
      and c.statut <> 'annulee'
      and (c.created_at at time zone 'UTC')::date between v_debut_comp and p_fin
  ),
  charges_cur as (
    select lower(a.nom) as cle, d.montant_cfa as m
    from public.depenses d
    left join public.me_activites a on a.id = d.activite_id
    where d.restaurant_id in (select id from restos)
      and coalesce(d.date_echeance, (d.created_at at time zone 'UTC')::date)
          between p_debut and p_fin
  ),
  charges_cmp as (
    select lower(a.nom) as cle, d.montant_cfa as m
    from public.depenses d
    left join public.me_activites a on a.id = d.activite_id
    where d.restaurant_id in (select id from restos)
      and coalesce(d.date_echeance, (d.created_at at time zone 'UTC')::date)
          between v_debut_comp and v_fin_comp
  ),
  acts as (
    select distinct on (lower(a.nom)) lower(a.nom) as cle, a.nom
    from public.me_activites a
    where a.restaurant_id in (select id from restos)
    order by lower(a.nom), a.nom
  )
  select jsonb_build_object(
    'jours',      v_jours,
    'debut',      p_debut,
    'fin',        p_fin,
    'debut_comp', v_debut_comp,
    'fin_comp',   v_fin_comp,
    'ca', round(coalesce((
      select sum(m) from ventes where jour between p_debut and p_fin
    ), 0))::bigint,
    'ca_precedent', round(coalesce((
      select sum(m) from ventes where jour between v_debut_comp and v_fin_comp
    ), 0))::bigint,
    'charges', round(coalesce((select sum(m) from charges_cur), 0))::bigint,
    'charges_precedent', round(coalesce((select sum(m) from charges_cmp), 0))::bigint,
    'charges_non_affectees', round(coalesce((
      select sum(m) from charges_cur where cle is null
    ), 0))::bigint,
    'activites', coalesce((
      select jsonb_agg(x order by (x->>'ca')::bigint desc, x->>'activite')
      from (
        select jsonb_build_object(
          'activite', acts.nom,
          'ca', round(coalesce((
            select sum(m) from ventes s
            where s.cle = acts.cle and s.jour between p_debut and p_fin
          ), 0))::bigint,
          'ca_precedent', round(coalesce((
            select sum(m) from ventes s
            where s.cle = acts.cle and s.jour between v_debut_comp and v_fin_comp
          ), 0))::bigint,
          'articles', coalesce((
            select sum(q) from ventes s
            where s.cle = acts.cle and s.jour between p_debut and p_fin
          ), 0),
          'charges', round(coalesce((
            select sum(m) from charges_cur ch where ch.cle = acts.cle
          ), 0))::bigint
        ) as x
        from acts
      ) t
    ), '[]'::jsonb),
    'par_jour', coalesce((
      select jsonb_agg(
               jsonb_build_object(
                 'jour', g::date,
                 'ca', round(coalesce((
                   select sum(m) from ventes s where s.jour = g::date
                 ), 0))::bigint
               ) order by g
             )
      from generate_series(p_debut, p_fin, interval '1 day') g
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

revoke execute on function public.admin_performance_plage(uuid, date, date, date, date)
  from public, anon;
grant  execute on function public.admin_performance_plage(uuid, date, date, date, date)
  to authenticated;

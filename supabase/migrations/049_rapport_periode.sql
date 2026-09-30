-- 049 - rapport_periode : rapport pour toute plage de dates (hebdo ou mensuel)
-- Même logique que rapport_mensuel mais générique : pas de charges fixes (elles sont mensuelles).

begin;

create or replace function public.rapport_periode(
  p_debut         date,
  p_fin           date,         -- borne exclusive (p_debut + 7 pour une semaine)
  p_restaurant_id uuid default null
)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_rest_id  uuid;
  v_result   jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  v_rest_id := coalesce(p_restaurant_id, public.restaurant_courant());

  select jsonb_build_object(
    'debut',           p_debut::text,
    'fin',             (p_fin - interval '1 day')::text,
    'restaurant_nom',  (select nom from public.restaurants where id = v_rest_id),

    'ca', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut        <> 'annulee'
        and  c.created_at::date >= p_debut
        and  c.created_at::date <  p_fin
    ), 0)::bigint,

    'nb_commandes', coalesce((
      select count(distinct c.id)
      from   public.commandes c
      where  c.restaurant_id = v_rest_id
        and  c.statut        <> 'annulee'
        and  c.created_at::date >= p_debut
        and  c.created_at::date <  p_fin
    ), 0)::bigint,

    'achats_total', coalesce((
      select sum(a.montant)
      from   public.achats a
      where  a.restaurant_id = v_rest_id
        and  a.achete_le >= p_debut
        and  a.achete_le <  p_fin
    ), 0)::bigint,

    'achats_par_categorie', coalesce((
      select jsonb_agg(
        jsonb_build_object('nom', ca.nom, 'emoji', ca.emoji, 'montant', s.total)
        order by s.total desc
      )
      from (
        select a.categorie_id, sum(a.montant) as total
        from   public.achats a
        where  a.restaurant_id = v_rest_id
          and  a.achete_le >= p_debut
          and  a.achete_le <  p_fin
        group by a.categorie_id
      ) s
      join public.categories_achats ca on ca.id = s.categorie_id
    ), '[]'::jsonb),

    'charges_fixes',  0::bigint,
    'charges_detail', '[]'::jsonb

  ) into v_result;

  return v_result || jsonb_build_object(
    'benefice_net', (v_result->>'ca')::bigint - (v_result->>'achats_total')::bigint,
    'solde',        (v_result->>'ca')::bigint - (v_result->>'achats_total')::bigint
  );
end;
$fn$;

revoke execute on function public.rapport_periode(date, date, uuid) from public, anon;
grant  execute on function public.rapport_periode(date, date, uuid) to   authenticated;

commit;

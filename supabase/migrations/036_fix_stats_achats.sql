-- 036 - Correctif : stats_achats "aggregate function calls cannot be nested"
-- jsonb_agg(jsonb_build_object(..., sum(...), count(...))) imbrique des agrégats.
-- Fix : isoler sum/count dans une sous-requête, puis jsonb_agg sur le résultat.
-- Idempotent. Aucune table modifiée.

create or replace function public.stats_achats()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_debut_semaine timestamptz := date_trunc('week',  now());
  v_debut_mois    timestamptz := date_trunc('month', now());
  v_debut         timestamptz := least(v_debut_semaine, v_debut_mois);
  v_result        jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  select jsonb_build_object(
    'total_semaine', (
      select coalesce(sum(montant), 0)
      from public.achats
      where restaurant_id = public.restaurant_courant()
        and achete_le >= v_debut_semaine
    ),
    'total_mois', (
      select coalesce(sum(montant), 0)
      from public.achats
      where restaurant_id = public.restaurant_courant()
        and achete_le >= v_debut_mois
    ),
    'par_categorie', (
      -- Sous-requête : sum/count calculés d'abord, jsonb_agg ensuite
      select coalesce(jsonb_agg(d.row_data), '[]')
      from (
        select jsonb_build_object(
          'categorie_id',   c.id,
          'nom',            c.nom,
          'emoji',          c.emoji,
          'total_semaine',  coalesce(sum(a.montant) filter (where a.achete_le >= v_debut_semaine), 0),
          'total_mois',     coalesce(sum(a.montant) filter (where a.achete_le >= v_debut_mois),    0),
          'nombre_semaine', count(a.id)             filter (where a.achete_le >= v_debut_semaine),
          'nombre_mois',    count(a.id)             filter (where a.achete_le >= v_debut_mois)
        ) as row_data
        from public.categories_achats c
        left join public.achats a
          on a.categorie_id = c.id
          and a.restaurant_id = public.restaurant_courant()
          and a.achete_le >= v_debut
        where c.restaurant_id = public.restaurant_courant()
        group by c.id, c.nom, c.emoji
      ) d
    ),
    'achats_recents', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',        a.id,
        'nom',       c.nom,
        'emoji',     c.emoji,
        'montant',   a.montant,
        'note',      a.note,
        'achete_le', a.achete_le
      ) order by a.achete_le desc), '[]')
      from public.achats a
      join public.categories_achats c on c.id = a.categorie_id
      where a.restaurant_id = public.restaurant_courant()
        and a.achete_le >= v_debut
    )
  )
  into v_result;
  return v_result;
end;
$fn$;

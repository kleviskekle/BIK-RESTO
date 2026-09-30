-- 037 - Nouveau RPC lister_achats_annee pour la refonte du module Achats
-- Retourne tous les achats de l'année courante avec infos catégorie.
-- Le filtrage par période (aujourd'hui, semaine, mois, perso) se fait côté Flutter.
-- Idempotent. Aucune table modifiée.

create or replace function public.lister_achats_annee()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',        a.id,
      'nom',       c.nom,
      'emoji',     c.emoji,
      'montant',   a.montant,
      'note',      a.note,
      'achete_le', a.achete_le
    ) order by a.achete_le desc)
    from public.achats a
    join public.categories_achats c on c.id = a.categorie_id
    where a.restaurant_id = public.restaurant_courant()
      and a.achete_le >= date_trunc('year', now())
  ), '[]'::jsonb);
end;
$fn$;

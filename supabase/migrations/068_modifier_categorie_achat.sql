-- 068 - Renommage des catégories d'achats (prédéfinies incluses)
-- La fonction enregistrer_categorie_achat bloque les catégories prédéfinies.
-- Cette nouvelle fonction permet de modifier nom et emoji de toutes les catégories.

create or replace function public.modifier_categorie_achat(
  p_id    uuid,
  p_nom   text,
  p_emoji text default null
) returns void language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  p_nom := trim(p_nom);
  if char_length(p_nom) < 2 then raise exception 'NOM_TROP_COURT'; end if;
  update public.categories_achats
     set nom   = p_nom,
         emoji = coalesce(nullif(trim(p_emoji), ''), emoji)
   where id            = p_id
     and restaurant_id = public.restaurant_courant();
  if not found then raise exception 'CATEGORIE_INTROUVABLE'; end if;
end;
$fn$;

revoke execute on function public.modifier_categorie_achat(uuid, text, text) from public, anon, authenticated;
grant  execute on function public.modifier_categorie_achat(uuid, text, text) to   authenticated;

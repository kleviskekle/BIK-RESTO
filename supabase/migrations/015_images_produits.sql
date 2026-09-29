-- 015 - Images des produits
-- Prerequis : migrations 001 a 014. Relancable. Tout ou rien (transaction).
--
--   * produits.image_url : URL (Supabase Storage ou autre) ou chemin local
--     d'application ("assets/images/biere.png"). Vide = vignette par defaut.
--   * Bucket Storage public "produits" (images <= 2 Mo) : lecture publique,
--     depot / remplacement / suppression reserves au manager et a l'admin.
--   * lister_produits_vente, catalogue_manager et enregistrer_produit
--     renvoient / acceptent l'image.

begin;

alter table public.produits add column if not exists image_url text;

-- -----------------------------------------------------------------------------
-- 1. Stockage des images
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('produits', 'produits', true, 2097152, array['image/jpeg', 'image/png', 'image/webp', 'image/gif'])
on conflict (id) do update
set public = true,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists produits_images_depot on storage.objects;
create policy produits_images_depot on storage.objects
for insert to authenticated
with check (bucket_id = 'produits' and public.role_courant() in ('manager', 'admin'));

drop policy if exists produits_images_remplacement on storage.objects;
create policy produits_images_remplacement on storage.objects
for update to authenticated
using (bucket_id = 'produits' and public.role_courant() in ('manager', 'admin'))
with check (bucket_id = 'produits' and public.role_courant() in ('manager', 'admin'));

drop policy if exists produits_images_suppression on storage.objects;
create policy produits_images_suppression on storage.objects
for delete to authenticated
using (bucket_id = 'produits' and public.role_courant() in ('manager', 'admin'));

-- -----------------------------------------------------------------------------
-- 2. Carte : + image (version 007 + image_url)
-- -----------------------------------------------------------------------------
drop function if exists public.lister_produits_vente();
create or replace function public.lister_produits_vente()
returns table (
  id uuid,
  nom text,
  prix_vente_cfa bigint,
  activite_id uuid,
  activite_nom text,
  stock_actuel int,
  suivi_stock boolean,
  image_url text
)
language plpgsql
stable
security definer
set search_path = public
as $fn$
#variable_conflict use_column
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  return query
  select p.id, p.nom::text, round(p.prix_vente_cfa)::bigint, a.id, a.nom::text,
         coalesce(p.stock_actuel, 0), coalesce(p.suivi_stock, false), p.image_url
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where a.restaurant_id = v.restaurant_id
  and coalesce(p.en_vente, true)
  and not p.archive
  and (v.role::text <> 'serveuse' or a.visible_service)
  and (v.role::text <> 'brochettier' or a.poste_preparation = 'grill')
  order by a.nom, p.nom;
end;
$fn$;

revoke execute on function public.lister_produits_vente() from public, anon;
grant execute on function public.lister_produits_vente() to authenticated;

-- -----------------------------------------------------------------------------
-- 3. Catalogue (manager) : + image
-- -----------------------------------------------------------------------------
create or replace function public.catalogue_manager()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', a.id,
           'nom', a.nom,
           'poste', a.poste_preparation,
           'visible_service', a.visible_service,
           'articles', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'id', p.id,
                      'nom', p.nom,
                      'prix', round(p.prix_vente_cfa)::bigint,
                      'en_vente', coalesce(p.en_vente, true),
                      'suivi_stock', coalesce(p.suivi_stock, false),
                      'stock', coalesce(p.stock_actuel, 0),
                      'image_url', p.image_url
                    ) order by p.nom)
             from public.produits p
             where p.activite_id = a.id
             and not p.archive
           ), '[]'::jsonb)
         ) order by a.nom), '[]'::jsonb)
  into v_resultat
  from public.me_activites a
  where a.restaurant_id = v.restaurant_id;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 4. Creation / modification d'article : + image
--    p_image_url : null = inchangee, '' = retiree, sinon nouvelle valeur.
-- -----------------------------------------------------------------------------
drop function if exists public.enregistrer_produit(uuid, uuid, text, numeric, boolean, boolean, int);
create or replace function public.enregistrer_produit(
  p_id uuid,
  p_activite_id uuid,
  p_nom text,
  p_prix numeric,
  p_en_vente boolean,
  p_suivi_stock boolean,
  p_stock int,
  p_image_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_nom text := trim(coalesce(p_nom, ''));
  v_image text := nullif(trim(coalesce(p_image_url, '')), '');
  v_id uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if length(v_nom) < 2 or length(v_nom) > 100 then
    raise exception 'NOM_INVALIDE';
  end if;
  if p_prix is null or p_prix <= 0 or p_prix > 10000000 or p_prix <> round(p_prix) then
    raise exception 'PRIX_INVALIDE';
  end if;
  if p_stock is not null and p_stock < 0 then
    raise exception 'STOCK_INVALIDE';
  end if;
  if v_image is not null and (
    length(v_image) > 1000
    or not (v_image ~* '^https?://' or v_image ~ '^assets/')
  ) then
    raise exception 'IMAGE_INVALIDE';
  end if;
  if not exists (
    select 1 from public.me_activites a
    where a.id = p_activite_id and a.restaurant_id = v.restaurant_id
  ) then
    raise exception 'ACTIVITE_INVALIDE';
  end if;

  if exists (
    select 1 from public.produits p
    where p.activite_id = p_activite_id
    and lower(p.nom) = lower(v_nom)
    and not p.archive
    and p.id is distinct from p_id
  ) then
    raise exception 'PRODUIT_EXISTE';
  end if;

  if p_id is null then
    insert into public.produits (activite_id, nom, prix_vente_cfa, en_vente, suivi_stock, stock_actuel, image_url)
    values (p_activite_id, v_nom, p_prix, coalesce(p_en_vente, true),
            coalesce(p_suivi_stock, false), coalesce(p_stock, 0), v_image)
    returning id into v_id;
  else
    update public.produits p
    set activite_id = p_activite_id,
        nom = v_nom,
        prix_vente_cfa = p_prix,
        en_vente = coalesce(p_en_vente, true),
        suivi_stock = coalesce(p_suivi_stock, false),
        stock_actuel = coalesce(p_stock, p.stock_actuel),
        image_url = case when p_image_url is null then p.image_url else v_image end
    where p.id = p_id
    and not p.archive
    and p.activite_id in (select a.id from public.me_activites a where a.restaurant_id = v.restaurant_id)
    returning p.id into v_id;

    if v_id is null then
      raise exception 'PRODUIT_INTROUVABLE';
    end if;
  end if;

  return jsonb_build_object('id', v_id);
end;
$fn$;

revoke execute on function public.enregistrer_produit(uuid, uuid, text, numeric, boolean, boolean, int, text) from public, anon;
grant execute on function public.enregistrer_produit(uuid, uuid, text, numeric, boolean, boolean, int, text) to authenticated;

commit;

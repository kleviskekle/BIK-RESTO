-- 041 : Prix d'achat par article (calcul de rentabilité)
-- Ajoute la colonne prix_achat sur produits,
-- met à jour catalogue_manager et enregistrer_produit.
-- Prerequis : migrations 001 à 040.

begin;

-- 1. Colonne prix_achat (0 = non renseigné par défaut)
alter table public.produits
  add column if not exists prix_achat integer not null default 0;

-- 2. catalogue_manager : inclut prix_achat dans la liste des articles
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
                      'prix_achat', coalesce(p.prix_achat, 0),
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

-- 3. enregistrer_produit : accepte p_prix_achat
drop function if exists public.enregistrer_produit(uuid, uuid, text, numeric, boolean, boolean, int, text);
create or replace function public.enregistrer_produit(
  p_id         uuid,
  p_activite_id uuid,
  p_nom        text,
  p_prix       numeric,
  p_prix_achat integer default 0,
  p_en_vente   boolean default true,
  p_suivi_stock boolean default false,
  p_stock      int     default 0,
  p_image_url  text    default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_nom   text := trim(coalesce(p_nom, ''));
  v_image text := nullif(trim(coalesce(p_image_url, '')), '');
  v_id    uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if length(v_nom) < 2 or length(v_nom) > 100 then
    raise exception 'NOM_INVALIDE';
  end if;
  if p_prix is null or p_prix <= 0 or p_prix > 10000000 or p_prix <> round(p_prix) then
    raise exception 'PRIX_INVALIDE';
  end if;
  if p_prix_achat is not null and p_prix_achat < 0 then
    raise exception 'PRIX_ACHAT_INVALIDE';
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
    insert into public.produits
      (activite_id, nom, prix_vente_cfa, prix_achat, en_vente, suivi_stock, stock_actuel, image_url)
    values
      (p_activite_id, v_nom, p_prix, coalesce(p_prix_achat, 0),
       coalesce(p_en_vente, true), coalesce(p_suivi_stock, false),
       coalesce(p_stock, 0), v_image)
    returning id into v_id;
  else
    update public.produits p
    set activite_id   = p_activite_id,
        nom           = v_nom,
        prix_vente_cfa = p_prix,
        prix_achat    = coalesce(p_prix_achat, p.prix_achat),
        en_vente      = coalesce(p_en_vente, true),
        suivi_stock   = coalesce(p_suivi_stock, false),
        stock_actuel  = coalesce(p_stock, p.stock_actuel),
        image_url     = case when p_image_url is null then p.image_url else v_image end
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

revoke execute on function public.enregistrer_produit(uuid, uuid, text, numeric, integer, boolean, boolean, int, text)
  from public, anon;
grant execute on function public.enregistrer_produit(uuid, uuid, text, numeric, integer, boolean, boolean, int, text)
  to authenticated;

commit;

-- 069 - Catalogues achats : ventilation par rayon (Cuisine, Boissons, Glaces, Emballages…)
-- Ajoute une table catalogues_achats et lie categories_achats aux catalogues.
-- Permet de calculer la marge par rayon : CA Cuisine - Achats Cuisine = Marge Cuisine.

-- -----------------------------------------------------------------------
-- 1. Table catalogues_achats
-- -----------------------------------------------------------------------
create table public.catalogues_achats (
  id            uuid        primary key default gen_random_uuid(),
  restaurant_id uuid        not null references public.restaurants(id) on delete cascade,
  nom           text        not null check (char_length(trim(nom)) >= 2),
  emoji         text        not null default '📦',
  ordre         int         not null default 99,
  cree_le       timestamptz not null default now(),
  unique (restaurant_id, nom)
);

alter table public.catalogues_achats enable row level security;
create policy bik_catalogues_achats on public.catalogues_achats
  for all to authenticated
  using  (restaurant_id = public.restaurant_courant())
  with check (restaurant_id = public.restaurant_courant());

-- -----------------------------------------------------------------------
-- 2. Lien catalogue → catégorie
-- -----------------------------------------------------------------------
alter table public.categories_achats
  add column catalogue_id uuid references public.catalogues_achats(id) on delete set null;

-- -----------------------------------------------------------------------
-- 3. Catalogues prédéfinis
-- -----------------------------------------------------------------------
create function public._init_catalogues_achats(p_restaurant_id uuid)
returns void language plpgsql security definer set search_path = public as $fn$
begin
  insert into public.catalogues_achats (restaurant_id, nom, emoji, ordre) values
    (p_restaurant_id, 'Cuisine',    '🍳', 1),
    (p_restaurant_id, 'Boissons',   '🧃', 2),
    (p_restaurant_id, 'Glaces',     '🍦', 3),
    (p_restaurant_id, 'Emballages', '📦', 4),
    (p_restaurant_id, 'Divers',     '🧺', 99)
  on conflict (restaurant_id, nom) do nothing;
end;
$fn$;
revoke execute on function public._init_catalogues_achats(uuid) from public, anon, authenticated;

-- Trigger pour les nouveaux restaurants
create function public._trigger_init_catalogues_achats()
returns trigger language plpgsql security definer set search_path = public as $fn$
begin
  perform public._init_catalogues_achats(new.id);
  return new;
end;
$fn$;
revoke execute on function public._trigger_init_catalogues_achats() from public, anon, authenticated;

create trigger trg_init_catalogues_achats
  after insert on public.restaurants for each row
  execute function public._trigger_init_catalogues_achats();

-- Seed pour les restaurants déjà en base
do $seed$
declare v_id uuid;
begin
  for v_id in select id from public.restaurants loop
    perform public._init_catalogues_achats(v_id);
  end loop;
end;
$seed$;

-- -----------------------------------------------------------------------
-- 4. RPCs catalogues
-- -----------------------------------------------------------------------

-- Lister les catalogues d'un restaurant
create or replace function public.lister_catalogues_achats()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager','admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',    c.id,
      'nom',   c.nom,
      'emoji', c.emoji,
      'ordre', c.ordre
    ) order by c.ordre, c.nom)
    from public.catalogues_achats c
    where c.restaurant_id = public.restaurant_courant()
  ), '[]'::jsonb);
end;
$fn$;
revoke execute on function public.lister_catalogues_achats() from public, anon, authenticated;
grant  execute on function public.lister_catalogues_achats() to   authenticated;

-- Créer un catalogue personnalisé
create or replace function public.enregistrer_catalogue_achat(
  p_nom   text,
  p_emoji text default '📦'
) returns uuid language plpgsql security definer set search_path = public as $fn$
declare v_id uuid;
begin
  perform public.exiger_employe(array['manager','admin']);
  p_nom := trim(p_nom);
  if char_length(p_nom) < 2 then raise exception 'NOM_TROP_COURT'; end if;
  insert into public.catalogues_achats(restaurant_id, nom, emoji)
  values (public.restaurant_courant(), p_nom, coalesce(nullif(trim(p_emoji),''),'📦'))
  returning id into v_id;
  return v_id;
end;
$fn$;
revoke execute on function public.enregistrer_catalogue_achat(text, text) from public, anon, authenticated;
grant  execute on function public.enregistrer_catalogue_achat(text, text) to   authenticated;

-- Lier une catégorie à un catalogue (p_catalogue_id = null pour délier)
create or replace function public.lier_categorie_achat_au_catalogue(
  p_categorie_id  uuid,
  p_catalogue_id  uuid default null
) returns void language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager','admin']);
  update public.categories_achats
     set catalogue_id = p_catalogue_id
   where id            = p_categorie_id
     and restaurant_id = public.restaurant_courant();
  if not found then raise exception 'CATEGORIE_INTROUVABLE'; end if;
end;
$fn$;
revoke execute on function public.lier_categorie_achat_au_catalogue(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.lier_categorie_achat_au_catalogue(uuid, uuid) to   authenticated;

-- -----------------------------------------------------------------------
-- 5. Mise à jour lister_categories_achats (ajoute infos catalogue)
-- -----------------------------------------------------------------------
drop function if exists public.lister_categories_achats() cascade;

create function public.lister_categories_achats()
returns table (
  id              uuid,
  nom             text,
  emoji           text,
  predefinies     boolean,
  catalogue_id    uuid,
  catalogue_nom   text,
  catalogue_emoji text
)
language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager','admin']);
  return query
    select c.id, c.nom, c.emoji, c.predefinies,
           c.catalogue_id,
           ca.nom  as catalogue_nom,
           ca.emoji as catalogue_emoji
    from   public.categories_achats c
    left   join public.catalogues_achats ca on ca.id = c.catalogue_id
    where  c.restaurant_id = public.restaurant_courant()
    order  by c.predefinies desc, c.nom;
end;
$fn$;

revoke execute on function public.lister_categories_achats() from public, anon, authenticated;
grant  execute on function public.lister_categories_achats() to   authenticated;

-- -----------------------------------------------------------------------
-- 6. Mise à jour lister_achats_annee (ajoute categorie_id + infos catalogue)
-- -----------------------------------------------------------------------
drop function if exists public.lister_achats_annee() cascade;

create function public.lister_achats_annee()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager','admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',              a.id,
      'nom',             c.nom,
      'emoji',           c.emoji,
      'categorie_id',    a.categorie_id,
      'catalogue_id',    c.catalogue_id,
      'catalogue_nom',   ca.nom,
      'catalogue_emoji', ca.emoji,
      'montant',         a.montant,
      'note',            a.note,
      'achete_le',       a.achete_le
    ) order by a.achete_le desc)
    from  public.achats a
    join  public.categories_achats c on c.id = a.categorie_id
    left  join public.catalogues_achats ca on ca.id = c.catalogue_id
    where a.restaurant_id = public.restaurant_courant()
      and a.achete_le >= date_trunc('year', now())
  ), '[]'::jsonb);
end;
$fn$;

revoke execute on function public.lister_achats_annee() from public, anon, authenticated;
grant  execute on function public.lister_achats_annee() to   authenticated;

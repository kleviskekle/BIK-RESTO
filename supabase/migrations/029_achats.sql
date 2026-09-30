-- 029 - Module Achats Resto
-- Suivi des dépenses d'approvisionnement (achats fournisseurs).
-- Prerequis : migrations 001 à 028. Relancable (idempotent). Tout ou rien.

begin;

-- -----------------------------------------------------------------------
-- 1. Tables
-- -----------------------------------------------------------------------
create table if not exists public.categories_achats (
  id            uuid        primary key default gen_random_uuid(),
  restaurant_id uuid        not null references public.restaurants(id) on delete cascade,
  nom           text        not null check (char_length(trim(nom)) >= 2),
  emoji         text        not null default '🛒',
  predefinies   boolean     not null default false,
  cree_le       timestamptz not null default now(),
  constraint categories_achats_unique unique (restaurant_id, nom)
);

create table if not exists public.achats (
  id            uuid        primary key default gen_random_uuid(),
  restaurant_id uuid        not null references public.restaurants(id) on delete cascade,
  categorie_id  uuid        not null references public.categories_achats(id) on delete restrict,
  montant       integer     not null check (montant > 0),
  note          text,
  achete_le     timestamptz not null default now(),
  cree_le       timestamptz not null default now()
);

create index if not exists idx_achats_restaurant on public.achats (restaurant_id, achete_le desc);

-- -----------------------------------------------------------------------
-- 2. RLS
-- -----------------------------------------------------------------------
alter table public.categories_achats enable row level security;
alter table public.achats            enable row level security;

drop policy if exists bik_categories_achats on public.categories_achats;
create policy bik_categories_achats on public.categories_achats
  for all to authenticated
  using  (restaurant_id = public.restaurant_courant())
  with check (restaurant_id = public.restaurant_courant());

drop policy if exists bik_achats on public.achats;
create policy bik_achats on public.achats
  for all to authenticated
  using  (restaurant_id = public.restaurant_courant())
  with check (restaurant_id = public.restaurant_courant());

-- -----------------------------------------------------------------------
-- 3. Catégories prédéfinies
-- -----------------------------------------------------------------------
create or replace function public._init_categories_achats(p_restaurant_id uuid)
returns void language plpgsql security definer set search_path = public as $fn$
begin
  insert into public.categories_achats (restaurant_id, nom, emoji, predefinies) values
    (p_restaurant_id, 'Huile',             '🛢️', true),
    (p_restaurant_id, 'Légumes et autres', '🥦',  true),
    (p_restaurant_id, 'Spaghetti',         '🍝',  true),
    (p_restaurant_id, 'Gaz',               '💨',  true),
    (p_restaurant_id, 'Charbon',           '🪵',  true),
    (p_restaurant_id, 'Serviettes',        '🧻',  true),
    (p_restaurant_id, 'Œufs',             '🥚',  true),
    (p_restaurant_id, 'Pain chawarma',     '🌯',  true),
    (p_restaurant_id, 'Pain burger',       '🍔',  true),
    (p_restaurant_id, 'Mayonnaise',        '🧴',  true)
  on conflict (restaurant_id, nom) do nothing;
end;
$fn$;

revoke execute on function public._init_categories_achats(uuid) from public, anon, authenticated;

create or replace function public._trigger_init_categories_achats()
returns trigger language plpgsql security definer set search_path = public as $fn$
begin
  perform public._init_categories_achats(new.id);
  return new;
end;
$fn$;

revoke execute on function public._trigger_init_categories_achats() from public, anon, authenticated;

drop trigger if exists trg_init_categories_achats on public.restaurants;
create trigger trg_init_categories_achats
  after insert on public.restaurants for each row
  execute function public._trigger_init_categories_achats();

-- Initialiser pour les restaurants déjà en base
do $fn$
declare v_id uuid;
begin
  for v_id in select id from public.restaurants loop
    perform public._init_categories_achats(v_id);
  end loop;
end;
$fn$;

-- -----------------------------------------------------------------------
-- 4. RPCs
-- -----------------------------------------------------------------------

-- Lister les catégories (prédéfinies puis personnalisées, par ordre alphabétique)
create or replace function public.lister_categories_achats()
returns table (id uuid, nom text, emoji text, predefinies boolean)
language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe('manager', 'admin');
  return query
    select c.id, c.nom, c.emoji, c.predefinies
    from   public.categories_achats c
    where  c.restaurant_id = public.restaurant_courant()
    order  by c.predefinies desc, c.nom;
end;
$fn$;

-- Créer ou modifier une catégorie personnalisée
create or replace function public.enregistrer_categorie_achat(
  p_id    uuid    default null,
  p_nom   text    default '',
  p_emoji text    default '🛒'
) returns uuid language plpgsql security definer set search_path = public as $fn$
declare v_id uuid;
begin
  perform public.exiger_employe('manager', 'admin');
  p_nom := trim(p_nom);
  if char_length(p_nom) < 2 then raise exception 'NOM_TROP_COURT'; end if;
  if p_id is null then
    insert into public.categories_achats (restaurant_id, nom, emoji, predefinies)
    values (public.restaurant_courant(), p_nom, p_emoji, false)
    returning id into v_id;
  else
    update public.categories_achats
    set nom = p_nom, emoji = p_emoji
    where id = p_id
      and restaurant_id = public.restaurant_courant()
      and not predefinies
    returning id into v_id;
    if v_id is null then raise exception 'CATEGORIE_INTROUVABLE'; end if;
  end if;
  return v_id;
end;
$fn$;

-- Supprimer une catégorie personnalisée (bloqué si des achats y existent)
create or replace function public.supprimer_categorie_achat(p_id uuid)
returns text language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe('manager', 'admin');
  if exists (select 1 from public.achats where categorie_id = p_id) then
    raise exception 'CATEGORIE_EN_USE'
      using hint = 'Cette catégorie contient des achats enregistrés.';
  end if;
  delete from public.categories_achats
  where id = p_id
    and restaurant_id = public.restaurant_courant()
    and not predefinies;
  return 'supprime';
end;
$fn$;

-- Enregistrer un achat
create or replace function public.enregistrer_achat(
  p_categorie_id uuid,
  p_montant      integer,
  p_note         text        default null,
  p_achete_le    timestamptz default now()
) returns uuid language plpgsql security definer set search_path = public as $fn$
declare v_id uuid;
begin
  perform public.exiger_employe('manager', 'admin');
  if p_montant <= 0 then raise exception 'MONTANT_INVALIDE'; end if;
  if not exists (
    select 1 from public.categories_achats
    where id = p_categorie_id and restaurant_id = public.restaurant_courant()
  ) then raise exception 'CATEGORIE_INTROUVABLE'; end if;
  insert into public.achats (restaurant_id, categorie_id, montant, note, achete_le)
  values (
    public.restaurant_courant(),
    p_categorie_id,
    p_montant,
    nullif(trim(coalesce(p_note, '')), ''),
    p_achete_le
  )
  returning id into v_id;
  return v_id;
end;
$fn$;

-- Supprimer un achat
create or replace function public.supprimer_achat(p_id uuid)
returns text language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe('manager', 'admin');
  delete from public.achats
  where id = p_id and restaurant_id = public.restaurant_courant();
  return 'supprime';
end;
$fn$;

-- Statistiques semaine et mois courants
-- Inclut toutes les catégories même sans achats (total = 0).
create or replace function public.stats_achats()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_debut_semaine timestamptz := date_trunc('week',  now());
  v_debut_mois    timestamptz := date_trunc('month', now());
  -- Couvre le cas où la semaine commence avant le mois (début de mois)
  v_debut         timestamptz := least(v_debut_semaine, v_debut_mois);
  v_result        jsonb;
begin
  perform public.exiger_employe('manager', 'admin');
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
      select coalesce(jsonb_agg(jsonb_build_object(
        'categorie_id',   c.id,
        'nom',            c.nom,
        'emoji',          c.emoji,
        'total_semaine',  coalesce(sum(a.montant) filter (where a.achete_le >= v_debut_semaine), 0),
        'total_mois',     coalesce(sum(a.montant) filter (where a.achete_le >= v_debut_mois),    0),
        'nombre_semaine', count(a.id)             filter (where a.achete_le >= v_debut_semaine),
        'nombre_mois',    count(a.id)             filter (where a.achete_le >= v_debut_mois)
      )), '[]')
      from public.categories_achats c
      left join public.achats a
        on a.categorie_id = c.id
        and a.restaurant_id = public.restaurant_courant()
        and a.achete_le >= v_debut
      where c.restaurant_id = public.restaurant_courant()
      group by c.id, c.nom, c.emoji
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

commit;

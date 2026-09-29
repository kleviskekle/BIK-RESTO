-- 001 - Authentification des employes par code PIN
-- Prerequis : Authentication > Sign In / Providers > "Allow anonymous sign-ins" = ON
-- Script relancable sans risque (idempotent). Tout ou rien (transaction).
-- ATTENTION : les code_pin en clair sont remplaces par leur hash bcrypt.

begin;

create extension if not exists pgcrypto with schema extensions;

-- Un hash bcrypt fait 60 caracteres : la colonne doit etre en text.
-- (le trigger d'une execution precedente bloquerait la conversion)
drop trigger if exists trg_hacher_code_pin on public.utilisateurs;
alter table public.utilisateurs alter column code_pin type text;

-- 1. Hachage automatique des codes PIN (insert / update)
create or replace function public.hacher_code_pin()
returns trigger
language plpgsql
set search_path = public, extensions
as $fn$
begin
  if new.code_pin is not null and new.code_pin !~ '^\$2[aby]\$' then
    if new.code_pin !~ '^[0-9]{4,6}$' then
      raise exception 'Le code PIN doit contenir 4 a 6 chiffres';
    end if;
    new.code_pin := crypt(new.code_pin, gen_salt('bf', 10));
  end if;
  return new;
end;
$fn$;

drop trigger if exists trg_hacher_code_pin on public.utilisateurs;

create trigger trg_hacher_code_pin
before insert or update of code_pin on public.utilisateurs
for each row execute function public.hacher_code_pin();

-- 2. Hachage des PIN deja saisis en clair
update public.utilisateurs
set code_pin = code_pin
where code_pin is not null
and code_pin !~ '^\$2[aby]\$';

-- 3. La colonne code_pin n'est plus lisible depuis l'API
do $fn$
declare
  colonnes text;
begin
  select string_agg(quote_ident(column_name), ', ')
  into colonnes
  from information_schema.columns
  where table_schema = 'public'
  and table_name = 'utilisateurs'
  and column_name <> 'code_pin';

  execute 'revoke select on public.utilisateurs from anon, authenticated';
  execute format('grant select (%s) on public.utilisateurs to authenticated', colonnes);
end;
$fn$;

-- 4. Tables techniques
create table if not exists public.sessions_employes (
  auth_uid uuid primary key references auth.users (id) on delete cascade,
  utilisateur_id uuid not null references public.utilisateurs (id) on delete cascade,
  restaurant_id uuid references public.restaurants (id) on delete cascade,
  ouverte_le timestamptz not null default now()
);

create table if not exists public.tentatives_pin (
  utilisateur_id uuid primary key references public.utilisateurs (id) on delete cascade,
  echecs int not null default 0,
  bloque_jusqu_a timestamptz
);

alter table public.sessions_employes enable row level security;
alter table public.tentatives_pin enable row level security;

-- 5. Fonctions RPC

create or replace function public.duree_session_employe()
returns interval
language sql
immutable
as $fn$ select interval '12 hours' $fn$;

create or replace function public.lister_restaurants()
returns table (id uuid, nom text)
language sql
stable
security definer
set search_path = public
as $fn$
  select r.id, r.nom::text
  from public.restaurants r
  where auth.uid() is not null
  order by r.nom;
$fn$;

create or replace function public.lister_employes(p_restaurant_id uuid)
returns table (id uuid, nom text, role text)
language sql
stable
security definer
set search_path = public
as $fn$
  select u.id, u.nom::text, u.role::text
  from public.utilisateurs u
  where auth.uid() is not null
  and u.restaurant_id = p_restaurant_id
  and coalesce(u.actif, true)
  and u.code_pin is not null
  order by u.nom;
$fn$;

create or replace function public.connexion_pin(p_utilisateur_id uuid, p_code_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $fn$
declare
  v_uid uuid := auth.uid();
  v_user public.utilisateurs%rowtype;
  v_tentative public.tentatives_pin%rowtype;
  v_max constant int := 5;
begin
  if v_uid is null then
    return jsonb_build_object('succes', false, 'erreur', 'NON_AUTHENTIFIE');
  end if;

  select * into v_tentative from public.tentatives_pin where utilisateur_id = p_utilisateur_id;
  if v_tentative.bloque_jusqu_a is not null and v_tentative.bloque_jusqu_a > now() then
    return jsonb_build_object(
      'succes', false,
      'erreur', 'COMPTE_BLOQUE',
      'secondes_restantes', ceil(extract(epoch from v_tentative.bloque_jusqu_a - now()))::int
    );
  end if;

  select * into v_user
  from public.utilisateurs
  where id = p_utilisateur_id
  and coalesce(actif, true);

  if not found or v_user.code_pin is null then
    return jsonb_build_object('succes', false, 'erreur', 'EMPLOYE_INTROUVABLE');
  end if;

  if v_user.code_pin <> crypt(coalesce(p_code_pin, ''), v_user.code_pin) then
    insert into public.tentatives_pin as t (utilisateur_id, echecs)
    values (p_utilisateur_id, 1)
    on conflict (utilisateur_id) do update
    set echecs = case when t.bloque_jusqu_a is not null then 1 else t.echecs + 1 end,
        bloque_jusqu_a = null
    returning * into v_tentative;

    if v_tentative.echecs >= v_max then
      update public.tentatives_pin
      set echecs = 0, bloque_jusqu_a = now() + interval '5 minutes'
      where utilisateur_id = p_utilisateur_id;
      return jsonb_build_object('succes', false, 'erreur', 'COMPTE_BLOQUE', 'secondes_restantes', 300);
    end if;

    return jsonb_build_object(
      'succes', false,
      'erreur', 'PIN_INCORRECT',
      'tentatives_restantes', v_max - v_tentative.echecs
    );
  end if;

  delete from public.tentatives_pin where utilisateur_id = p_utilisateur_id;

  insert into public.sessions_employes (auth_uid, utilisateur_id, restaurant_id, ouverte_le)
  values (v_uid, v_user.id, v_user.restaurant_id, now())
  on conflict (auth_uid) do update
  set utilisateur_id = excluded.utilisateur_id,
      restaurant_id = excluded.restaurant_id,
      ouverte_le = excluded.ouverte_le;

  return jsonb_build_object(
    'succes', true,
    'employe', jsonb_build_object(
      'id', v_user.id,
      'nom', v_user.nom,
      'role', v_user.role,
      'restaurant_id', v_user.restaurant_id
    )
  );
end;
$fn$;

create or replace function public.employe_courant()
returns jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  select jsonb_build_object(
    'id', u.id,
    'nom', u.nom,
    'role', u.role,
    'restaurant_id', u.restaurant_id
  )
  from public.sessions_employes s
  join public.utilisateurs u on u.id = s.utilisateur_id
  where s.auth_uid = auth.uid()
  and s.ouverte_le > now() - public.duree_session_employe()
  and coalesce(u.actif, true);
$fn$;

create or replace function public.deconnexion_employe()
returns void
language sql
security definer
set search_path = public
as $fn$
  delete from public.sessions_employes where auth_uid = auth.uid();
$fn$;

create or replace function public.utilisateur_courant_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $fn$
  select s.utilisateur_id
  from public.sessions_employes s
  where s.auth_uid = auth.uid()
  and s.ouverte_le > now() - public.duree_session_employe();
$fn$;

create or replace function public.role_courant()
returns text
language sql
stable
security definer
set search_path = public
as $fn$
  select u.role::text
  from public.utilisateurs u
  where u.id = public.utilisateur_courant_id();
$fn$;

-- 6. Droits d'execution
revoke execute on function public.lister_restaurants() from public, anon;
revoke execute on function public.lister_employes(uuid) from public, anon;
revoke execute on function public.connexion_pin(uuid, text) from public, anon;
revoke execute on function public.employe_courant() from public, anon;
revoke execute on function public.deconnexion_employe() from public, anon;
revoke execute on function public.utilisateur_courant_id() from public, anon;
revoke execute on function public.role_courant() from public, anon;

grant execute on function public.lister_restaurants() to authenticated;
grant execute on function public.lister_employes(uuid) to authenticated;
grant execute on function public.connexion_pin(uuid, text) to authenticated;
grant execute on function public.employe_courant() to authenticated;
grant execute on function public.deconnexion_employe() to authenticated;
grant execute on function public.utilisateur_courant_id() to authenticated;
grant execute on function public.role_courant() to authenticated;

commit;

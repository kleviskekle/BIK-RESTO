-- 025 - Appels & Equipes : messagerie rapide entre tous les membres
-- Prerequis : migrations 001 a 024. Relancable. Tout ou rien (transaction).
--
--   * appels : un appel d'un membre vers un autre membre du meme etablissement
--     (message court), accuse de reception (vu_le).
--   * Temps reel : publication Supabase Realtime ; RLS : seuls l'expediteur et
--     le destinataire voient l'appel.
--   * annuaire_appels() : membres actifs (hors soi), role, poste, en service.
--   * envoyer_appel(destinataire, message) : 10 s minimum entre deux appels
--     du meme expediteur vers le meme destinataire (APPEL_TROP_RAPIDE).
--   * mes_appels() : appels recus non vus (2 h) et appels envoyes (2 h).
--   * accuser_appel(id) : " J'ai vu / J'arrive " (destinataire uniquement).

begin;

create table if not exists public.appels (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants (id) on delete cascade,
  de_id uuid not null references public.utilisateurs (id) on delete cascade,
  vers_id uuid not null references public.utilisateurs (id) on delete cascade,
  message text not null,
  cree_le timestamptz not null default now(),
  vu_le timestamptz
);
create index if not exists appels_vers_cree on public.appels (vers_id, cree_le desc);
create index if not exists appels_de_cree on public.appels (de_id, cree_le desc);
alter table public.appels enable row level security;

-- Lecture (necessaire a Realtime, qui applique la RLS) : expediteur et destinataire.
grant select on public.appels to authenticated;
drop policy if exists appels_lecture_interesses on public.appels;
create policy appels_lecture_interesses
on public.appels
for select
to authenticated
using (
  restaurant_id = (select public.restaurant_courant())
  and (
    vers_id = (select public.utilisateur_courant_id())
    or de_id = (select public.utilisateur_courant_id())
  )
);

do $fn$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'appels'
  ) then
    alter publication supabase_realtime add table public.appels;
  end if;
end;
$fn$;

create or replace function public.annuaire_appels()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'cuisinier', 'brochettier', 'manager', 'admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', u.id,
             'nom', u.nom,
             'role', u.role,
             'poste', public.poste_employe(u),
             'en_service', exists (
               select 1 from public.sessions_employes s
               where s.utilisateur_id = u.id
               and s.ouverte_le > now() - public.duree_session_employe()
             )
           ) order by u.role, u.nom)
    from public.utilisateurs u
    where u.restaurant_id = v.restaurant_id
    and u.id <> v.id
    and coalesce(u.actif, true)
  ), '[]'::jsonb);
end;
$fn$;

create or replace function public.envoyer_appel(p_vers uuid, p_message text)
returns uuid
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_message text := btrim(coalesce(p_message, ''));
  v_id uuid;
begin
  v := public.exiger_employe(array['serveuse', 'cuisinier', 'brochettier', 'manager', 'admin']);

  if length(v_message) < 1 or length(v_message) > 200 then
    raise exception 'MESSAGE_INVALIDE';
  end if;
  if p_vers is null or p_vers = v.id or not exists (
    select 1 from public.utilisateurs u
    where u.id = p_vers and u.restaurant_id = v.restaurant_id and coalesce(u.actif, true)
  ) then
    raise exception 'DESTINATAIRE_INVALIDE';
  end if;

  -- Anti-spam : 10 s entre deux appels vers la meme personne
  perform pg_advisory_xact_lock(hashtext('appel:' || v.id::text || ':' || p_vers::text));
  if exists (
    select 1 from public.appels a
    where a.de_id = v.id and a.vers_id = p_vers
    and a.cree_le > now() - interval '10 seconds'
  ) then
    raise exception 'APPEL_TROP_RAPIDE';
  end if;

  insert into public.appels (restaurant_id, de_id, vers_id, message)
  values (v.restaurant_id, v.id, p_vers, v_message)
  returning id into v_id;
  return v_id;
end;
$fn$;

create or replace function public.mes_appels()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'cuisinier', 'brochettier', 'manager', 'admin']);
  return jsonb_build_object(
    'recus', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a.id, 'message', a.message, 'cree_le', a.cree_le, 'vu_le', a.vu_le,
               'de_id', a.de_id, 'de_nom', d.nom, 'de_role', d.role
             ) order by a.cree_le)
      from public.appels a
      join public.utilisateurs d on d.id = a.de_id
      where a.vers_id = v.id
      and a.vu_le is null
      and a.cree_le > now() - interval '2 hours'
    ), '[]'::jsonb),
    'envoyes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a.id, 'message', a.message, 'cree_le', a.cree_le, 'vu_le', a.vu_le,
               'vers_id', a.vers_id, 'vers_nom', d.nom, 'vers_role', d.role
             ) order by a.cree_le desc)
      from public.appels a
      join public.utilisateurs d on d.id = a.vers_id
      where a.de_id = v.id
      and a.cree_le > now() - interval '2 hours'
    ), '[]'::jsonb)
  );
end;
$fn$;

create or replace function public.accuser_appel(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'cuisinier', 'brochettier', 'manager', 'admin']);
  update public.appels
  set vu_le = coalesce(vu_le, now())
  where id = p_id and vers_id = v.id;
  if not found then
    raise exception 'APPEL_INTROUVABLE';
  end if;
end;
$fn$;

revoke execute on function public.annuaire_appels() from public, anon;
revoke execute on function public.envoyer_appel(uuid, text) from public, anon;
revoke execute on function public.mes_appels() from public, anon;
revoke execute on function public.accuser_appel(uuid) from public, anon;
grant execute on function public.annuaire_appels() to authenticated;
grant execute on function public.envoyer_appel(uuid, text) to authenticated;
grant execute on function public.mes_appels() to authenticated;
grant execute on function public.accuser_appel(uuid) to authenticated;

commit;

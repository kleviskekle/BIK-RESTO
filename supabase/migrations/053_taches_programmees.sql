-- 053 - Tâches programmées : déclenchement avec alerte sonore et blocage d'écran
-- Le manager programme des tâches assignées aux serveuses.
-- À l'heure dite, l'app de la serveuse affiche un écran de blocage + sonnerie.
-- Prérequis : migrations 001 à 052. Relancable. Tout ou rien (transaction).

begin;

-- ── Table ─────────────────────────────────────────────────────────────────────

create table if not exists public.scheduled_tasks (
  id                   uuid primary key default gen_random_uuid(),
  restaurant_id        uuid not null references public.restaurants(id) on delete cascade,
  title                text not null,
  description          text,
  assigned_to_user_id  uuid references public.utilisateurs(id) on delete set null,
  execution_time       timestamptz not null,
  status               text not null default 'pending'
    check (status in ('pending', 'started', 'completed')),
  created_by           uuid not null references public.utilisateurs(id),
  created_at           timestamptz not null default now()
);

create index if not exists scheduled_tasks_restaurant_idx
  on public.scheduled_tasks(restaurant_id, execution_time desc);
create index if not exists scheduled_tasks_user_status_idx
  on public.scheduled_tasks(assigned_to_user_id, status);

alter table public.scheduled_tasks enable row level security;

-- ── Temps réel : diffusion minimale ───────────────────────────────────────────

drop trigger if exists scheduled_tasks_diffusion on public.scheduled_tasks;
create trigger scheduled_tasks_diffusion
after insert or update on public.scheduled_tasks
for each row
execute function public.diffuser_changement();

-- Étend la RLS des canaux temps réel pour inclure scheduled_tasks
drop policy if exists bik_lecture_diffusions on realtime.messages;
create policy bik_lecture_diffusions
on realtime.messages
for select
to authenticated
using (
  realtime.messages.extension = 'broadcast'
  and (select realtime.topic()) in (
    'bik:' || (select public.restaurant_courant())::text || ':commandes',
    'bik:' || (select public.restaurant_courant())::text || ':appels',
    'bik:' || (select public.restaurant_courant())::text || ':scheduled_tasks'
  )
);

-- ── RPC : manager — lister les tâches du restaurant ──────────────────────────

drop function if exists public.lister_taches_manager();
create or replace function public.lister_taches_manager()
returns table(
  id                   uuid,
  restaurant_id        uuid,
  title                text,
  description          text,
  assigned_to_user_id  uuid,
  assigned_to_user_name text,
  execution_time       timestamptz,
  status               text,
  created_by           uuid,
  created_at           timestamptz
)
language plpgsql
stable
security definer
set search_path = public
as $fn$
begin
  perform exiger_employe(array['manager', 'admin']);
  return query
    select
      t.id,
      t.restaurant_id,
      t.title,
      t.description,
      t.assigned_to_user_id,
      trim(coalesce(u.prenom, '') || ' ' || coalesce(u.nom_famille, '')) as assigned_to_user_name,
      t.execution_time,
      t.status,
      t.created_by,
      t.created_at
    from public.scheduled_tasks t
    left join public.utilisateurs u on u.id = t.assigned_to_user_id
    where t.restaurant_id = restaurant_courant()
      and t.execution_time >= (now() - interval '24 hours')
    order by t.execution_time asc;
end;
$fn$;

-- ── RPC : serveuse — tâches actives qui lui sont assignées ───────────────────

drop function if exists public.mes_taches_actives();
create or replace function public.mes_taches_actives()
returns setof public.scheduled_tasks
language plpgsql
stable
security definer
set search_path = public
as $fn$
begin
  perform exiger_employe(array['serveuse', 'brochettier', 'cuisine', 'manager', 'admin']);
  return query
    select *
    from public.scheduled_tasks
    where restaurant_id = restaurant_courant()
      and status = 'pending'
      and (assigned_to_user_id = utilisateur_courant_id() or assigned_to_user_id is null)
      and execution_time >= (now() - interval '30 minutes')
    order by execution_time asc;
end;
$fn$;

-- ── RPC : manager — créer une tâche ──────────────────────────────────────────

drop function if exists public.creer_tache(text, text, uuid, timestamptz);
create or replace function public.creer_tache(
  p_title        text,
  p_description  text,
  p_assigned_to  uuid,
  p_execution_time timestamptz
)
returns public.scheduled_tasks
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_tache public.scheduled_tasks;
begin
  perform exiger_employe(array['manager', 'admin']);
  insert into public.scheduled_tasks
    (restaurant_id, title, description, assigned_to_user_id, execution_time, created_by)
  values
    (restaurant_courant(), p_title, p_description, p_assigned_to, p_execution_time, utilisateur_courant_id())
  returning * into v_tache;
  return v_tache;
end;
$fn$;

-- ── RPC : serveuse — démarrer une tâche ──────────────────────────────────────

drop function if exists public.demarrer_tache(uuid);
create or replace function public.demarrer_tache(p_tache_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
begin
  perform exiger_employe(array['serveuse', 'brochettier', 'cuisine', 'manager', 'admin']);
  update public.scheduled_tasks
  set status = 'started'
  where id = p_tache_id
    and restaurant_id = restaurant_courant()
    and (assigned_to_user_id = utilisateur_courant_id() or assigned_to_user_id is null)
    and status = 'pending';
end;
$fn$;

-- ── RPC : serveuse — terminer une tâche ──────────────────────────────────────

drop function if exists public.terminer_tache(uuid);
create or replace function public.terminer_tache(p_tache_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
begin
  perform exiger_employe(array['serveuse', 'brochettier', 'cuisine', 'manager', 'admin']);
  update public.scheduled_tasks
  set status = 'completed'
  where id = p_tache_id
    and restaurant_id = restaurant_courant()
    and (assigned_to_user_id = utilisateur_courant_id() or assigned_to_user_id is null)
    and status in ('pending', 'started');
end;
$fn$;

-- ── RPC : manager — supprimer une tâche ──────────────────────────────────────

drop function if exists public.supprimer_tache(uuid);
create or replace function public.supprimer_tache(p_tache_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
begin
  perform exiger_employe(array['manager', 'admin']);
  delete from public.scheduled_tasks
  where id = p_tache_id
    and restaurant_id = restaurant_courant();
end;
$fn$;

commit;

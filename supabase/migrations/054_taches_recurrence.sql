-- 054 - Tâches programmées : récurrence + planification multi-jours + vue serveuse
-- Prérequis : migration 053. Relancable. Tout ou rien (transaction).

begin;

-- ── Colonne récurrence ────────────────────────────────────────────────────────

alter table public.scheduled_tasks
  add column if not exists recurrence text not null default 'none'
    check (recurrence in ('none', 'daily', 'weekly', 'monthly'));

-- ── RPC : serveuse — toutes ses tâches (panel de suivi) ──────────────────────

drop function if exists public.mes_taches_serveuse();
create or replace function public.mes_taches_serveuse()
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
      and (assigned_to_user_id = utilisateur_courant_id() or assigned_to_user_id is null)
      and execution_time >= (now() - interval '7 days')
    order by execution_time asc;
end;
$fn$;

-- ── RPC : mis à jour — mes_taches_actives (supprime le filtre 30 min) ─────────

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
    order by execution_time asc;
end;
$fn$;

-- ── RPC : mis à jour — creer_tache (+ paramètre récurrence) ──────────────────

drop function if exists public.creer_tache(text, text, uuid, timestamptz);
create or replace function public.creer_tache(
  p_title          text,
  p_description    text,
  p_assigned_to    uuid,
  p_execution_time timestamptz,
  p_recurrence     text default 'none'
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
    (restaurant_id, title, description, assigned_to_user_id,
     execution_time, recurrence, created_by)
  values
    (restaurant_courant(), p_title, p_description, p_assigned_to,
     p_execution_time, coalesce(p_recurrence, 'none'), utilisateur_courant_id())
  returning * into v_tache;
  return v_tache;
end;
$fn$;

-- ── RPC : mis à jour — terminer_tache (gère la récurrence) ───────────────────

drop function if exists public.terminer_tache(uuid);
create or replace function public.terminer_tache(p_tache_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_tache public.scheduled_tasks;
  v_next  timestamptz;
begin
  perform exiger_employe(array['serveuse', 'brochettier', 'cuisine', 'manager', 'admin']);

  select * into v_tache
  from public.scheduled_tasks
  where id = p_tache_id
    and restaurant_id = restaurant_courant()
    and (assigned_to_user_id = utilisateur_courant_id() or assigned_to_user_id is null);

  if not found then return; end if;

  if v_tache.recurrence = 'none' then
    -- Tâche unique : marquer terminée définitivement
    update public.scheduled_tasks
    set status = 'completed'
    where id = p_tache_id;
  else
    -- Tâche récurrente : avancer à la prochaine occurrence et remettre en attente
    v_next := case v_tache.recurrence
      when 'daily'   then v_tache.execution_time + interval '1 day'
      when 'weekly'  then v_tache.execution_time + interval '7 days'
      when 'monthly' then v_tache.execution_time + interval '1 month'
      else v_tache.execution_time + interval '1 day'
    end;
    update public.scheduled_tasks
    set status = 'pending', execution_time = v_next
    where id = p_tache_id;
  end if;
end;
$fn$;

commit;

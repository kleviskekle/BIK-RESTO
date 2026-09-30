-- 028 - Optimisation Supabase Free Tier
-- Prerequis : migrations 001 a 027. Relancable. Tout ou rien (transaction).
--
--   1. Appels inter-equipes : suppression automatique des appels de plus de
--      24 heures (declencheur a chaque nouvel appel + tache pg_cron quotidienne
--      si l'extension pg_cron est deja activee).
--   2. Temps reel economique ("Broadcast from Database") : au lieu de
--      postgres_changes (ligne complete envoyee a chaque abonne, RLS evaluee
--      pour chaque abonne a chaque changement), un declencheur diffuse sur le
--      canal PRIVE bik:<restaurant>:<table> un message minimal :
--        {"id": ..., "op": "insert"|"update", "champs": ["statut", ...]}
--      (noms des champs modifies uniquement, aucune valeur). Les appareils
--      relisent les donnees par RPC. Lecture du canal : RLS sur
--      realtime.messages (membres de l'etablissement). Les tables commandes
--      et appels sont retirees de la publication supabase_realtime.
--   IMPORTANT : installer la nouvelle version de l'application sur tous les
--   appareils (les anciennes versions ecoutent postgres_changes).

begin;

-- -----------------------------------------------------------------------------
-- 1. Purge des appels de plus de 24 heures
-- -----------------------------------------------------------------------------
create index if not exists appels_cree on public.appels (cree_le);

create or replace function public.purger_appels_anciens()
returns integer
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_nb integer;
begin
  delete from public.appels where cree_le < now() - interval '1 day';
  get diagnostics v_nb = row_count;
  return v_nb;
end;
$fn$;

revoke execute on function public.purger_appels_anciens() from public, anon, authenticated;

create or replace function public.purger_appels_declencheur()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
begin
  perform public.purger_appels_anciens();
  return null;
end;
$fn$;

revoke execute on function public.purger_appels_declencheur() from public, anon, authenticated;

drop trigger if exists appels_purge on public.appels;
create trigger appels_purge
after insert on public.appels
for each statement
execute function public.purger_appels_declencheur();

-- Tache quotidienne (03:17 UTC) si pg_cron est active sur le projet.
do $fn$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('bik-purge-appels', '17 3 * * *', 'select public.purger_appels_anciens()');
  end if;
exception when others then
  raise notice 'pg_cron : tache non planifiee (%)', sqlerrm;
end;
$fn$;

-- Purge immediate
select public.purger_appels_anciens();

-- -----------------------------------------------------------------------------
-- 2. Diffusion minimale des changements (Broadcast from Database)
-- -----------------------------------------------------------------------------
create or replace function public.diffuser_changement()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_champs jsonb;
begin
  if tg_op = 'UPDATE' then
    select coalesce(jsonb_agg(n.key order by n.key), '[]'::jsonb)
    into v_champs
    from jsonb_each(to_jsonb(new)) n
    where (to_jsonb(old) -> n.key) is distinct from n.value;
    if v_champs = '[]'::jsonb then
      return null;
    end if;
  end if;

  -- Ne bloque jamais l'ecriture : en cas d'echec, les appareils se
  -- rabattent sur l'actualisation periodique.
  begin
    perform realtime.send(
      jsonb_build_object('id', new.id, 'op', lower(tg_op), 'champs', v_champs),
      'changement',
      'bik:' || new.restaurant_id::text || ':' || tg_table_name,
      true
    );
  exception when others then
    null;
  end;
  return null;
end;
$fn$;

revoke execute on function public.diffuser_changement() from public, anon, authenticated;

drop trigger if exists commandes_diffusion on public.commandes;
create trigger commandes_diffusion
after insert or update on public.commandes
for each row
execute function public.diffuser_changement();

drop trigger if exists appels_diffusion on public.appels;
create trigger appels_diffusion
after insert or update on public.appels
for each row
execute function public.diffuser_changement();

-- Lecture des canaux prives : uniquement ceux de son etablissement.
drop policy if exists bik_lecture_diffusions on realtime.messages;
create policy bik_lecture_diffusions
on realtime.messages
for select
to authenticated
using (
  realtime.messages.extension = 'broadcast'
  and (select realtime.topic()) in (
    'bik:' || (select public.restaurant_courant())::text || ':commandes',
    'bik:' || (select public.restaurant_courant())::text || ':appels'
  )
);

-- Plus de postgres_changes sur ces tables (seulement si la diffusion existe).
do $fn$
begin
  if exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'realtime' and p.proname = 'send'
  ) then
    if exists (select 1 from pg_publication_tables
               where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'commandes') then
      alter publication supabase_realtime drop table public.commandes;
    end if;
    if exists (select 1 from pg_publication_tables
               where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'appels') then
      alter publication supabase_realtime drop table public.appels;
    end if;
  else
    raise notice 'realtime.send absent : publication postgres_changes conservee';
  end if;
end;
$fn$;

commit;

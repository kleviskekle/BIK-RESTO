-- ============================================================
-- PRÉREQUIS : utilisateur_courant()
-- ============================================================
-- La migration 047 appelle public.utilisateur_courant() mais cette
-- fonction n'est pas créée dans les migrations 001-027.
-- On la définit ici comme alias de utilisateur_courant_id().
-- Idempotent (create or replace).

create or replace function public.utilisateur_courant()
returns uuid
language sql stable security definer set search_path = public
as $$
  select public.utilisateur_courant_id()
$$;

revoke execute on function public.utilisateur_courant() from public, anon;
grant  execute on function public.utilisateur_courant() to   authenticated;

-- ============================================================
-- 028_optimisation_free_tier.sql
-- ============================================================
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

-- ============================================================
-- 029_achats.sql
-- ============================================================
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

-- ============================================================
-- 030_charges_fixes.sql
-- ============================================================
-- 030 - Module Charges Fixes Obligatoires
-- Suivi des charges mensuelles incompressibles et de leur couverture progressive
-- par le chiffre d'affaires encaissé du mois.
-- Prerequis : migrations 001 à 029. Relancable (idempotent). Tout ou rien.

begin;

-- -----------------------------------------------------------------------
-- 1. Table
-- -----------------------------------------------------------------------
create table if not exists public.charges_fixes (
  id              uuid        primary key default gen_random_uuid(),
  restaurant_id   uuid        not null references public.restaurants(id) on delete cascade,
  libelle         text        not null check (char_length(trim(libelle)) >= 2),
  montant_mensuel integer     not null check (montant_mensuel > 0),
  ordre_priorite  integer     not null default 99,
  cree_le         timestamptz not null default now()
);

create index if not exists idx_charges_fixes_restaurant
  on public.charges_fixes (restaurant_id, ordre_priorite, cree_le);

-- -----------------------------------------------------------------------
-- 2. RLS
-- -----------------------------------------------------------------------
alter table public.charges_fixes enable row level security;

drop policy if exists bik_charges_fixes on public.charges_fixes;
create policy bik_charges_fixes on public.charges_fixes
  for all to authenticated
  using  (restaurant_id = public.restaurant_courant())
  with check (restaurant_id = public.restaurant_courant());

-- -----------------------------------------------------------------------
-- 3. Charges par défaut
-- -----------------------------------------------------------------------
create or replace function public._init_charges_fixes(p_restaurant_id uuid)
returns void language plpgsql security definer set search_path = public as $fn$
begin
  insert into public.charges_fixes (restaurant_id, libelle, montant_mensuel, ordre_priorite) values
    (p_restaurant_id, 'Loyer',                       300000, 1),
    (p_restaurant_id, 'Courant',                     150000, 2),
    (p_restaurant_id, 'Salaires',                    550000, 3),
    (p_restaurant_id, 'Impôts',                       30000, 4),
    (p_restaurant_id, 'Épargne sécurité',            250000, 5),
    (p_restaurant_id, 'Remboursement micro-finance', 400000, 6)
  on conflict do nothing;
end;
$fn$;

revoke execute on function public._init_charges_fixes(uuid) from public, anon, authenticated;

create or replace function public._trigger_init_charges_fixes()
returns trigger language plpgsql security definer set search_path = public as $fn$
begin
  perform public._init_charges_fixes(new.id);
  return new;
end;
$fn$;

revoke execute on function public._trigger_init_charges_fixes() from public, anon, authenticated;

drop trigger if exists trg_init_charges_fixes on public.restaurants;
create trigger trg_init_charges_fixes
  after insert on public.restaurants for each row
  execute function public._trigger_init_charges_fixes();

-- Initialiser pour les restaurants déjà en base
do $fn$
declare v_id uuid;
begin
  for v_id in select id from public.restaurants loop
    perform public._init_charges_fixes(v_id);
  end loop;
end;
$fn$;

-- -----------------------------------------------------------------------
-- 4. RPCs
-- -----------------------------------------------------------------------

-- Créer ou modifier une charge fixe
create or replace function public.enregistrer_charge_fixe(
  p_libelle         text,
  p_montant_mensuel integer,
  p_ordre_priorite  integer  default 99,
  p_id              uuid     default null
) returns uuid language plpgsql security definer set search_path = public as $fn$
declare v_id uuid;
begin
  perform public.exiger_employe('manager', 'admin');
  p_libelle := trim(p_libelle);
  if char_length(p_libelle) < 2  then raise exception 'LIBELLE_TROP_COURT';  end if;
  if p_montant_mensuel <= 0      then raise exception 'MONTANT_INVALIDE';     end if;

  if p_id is null then
    insert into public.charges_fixes (restaurant_id, libelle, montant_mensuel, ordre_priorite)
    values (public.restaurant_courant(), p_libelle, p_montant_mensuel, p_ordre_priorite)
    returning id into v_id;
  else
    update public.charges_fixes
    set libelle = p_libelle, montant_mensuel = p_montant_mensuel, ordre_priorite = p_ordre_priorite
    where id = p_id and restaurant_id = public.restaurant_courant()
    returning id into v_id;
    if v_id is null then raise exception 'CHARGE_INTROUVABLE'; end if;
  end if;
  return v_id;
end;
$fn$;

-- Supprimer une charge fixe
create or replace function public.supprimer_charge_fixe(p_id uuid)
returns text language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe('manager', 'admin');
  delete from public.charges_fixes
  where id = p_id and restaurant_id = public.restaurant_courant();
  return 'supprime';
end;
$fn$;

-- Statistiques de couverture : couverture progressive des charges par le CA du mois
create or replace function public.stats_charges_fixes()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_restaurant_id uuid        := public.restaurant_courant();
  v_debut_mois    timestamptz := date_trunc('month', now());
  v_ca_mois       integer;
  v_jours_ecoules integer;
  v_moyenne_jour  integer;
  v_result        jsonb;
begin
  perform public.exiger_employe('manager', 'admin');

  -- CA encaissé du mois courant (hors annulations)
  select coalesce(sum(total_cfa), 0)::integer
  into   v_ca_mois
  from   public.commandes
  where  restaurant_id = v_restaurant_id
    and  encaisse_le  >= v_debut_mois
    and  statut       <> 'annulee';

  -- Jours écoulés dans le mois (au moins 1 pour éviter la division par zéro)
  v_jours_ecoules := greatest(extract(day from now())::integer, 1);
  v_moyenne_jour  := v_ca_mois / v_jours_ecoules;

  -- Couverture progressive (window function sur l'ordre de priorité)
  with ordered as (
    select
      id, libelle, montant_mensuel, ordre_priorite,
      coalesce(
        sum(montant_mensuel) over (
          order by ordre_priorite, cree_le
          rows between unbounded preceding and 1 preceding
        ), 0
      ) as cumul_avant
    from public.charges_fixes
    where restaurant_id = v_restaurant_id
  )
  select jsonb_build_object(
    'total_charges', coalesce((select sum(montant_mensuel) from public.charges_fixes where restaurant_id = v_restaurant_id), 0),
    'ca_mois',       v_ca_mois,
    'jours_ecoules', v_jours_ecoules,
    'moyenne_jour',  v_moyenne_jour,
    'par_charge', coalesce(jsonb_agg(
      jsonb_build_object(
        'id',              id,
        'libelle',         libelle,
        'montant_mensuel', montant_mensuel,
        'ordre_priorite',  ordre_priorite,
        'montant_couvert', least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel),
        'montant_restant', greatest(montant_mensuel - least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel), 0),
        'couverture_pct',  round(least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel)::numeric / montant_mensuel * 100),
        'jours_restants',  case
          when v_moyenne_jour > 0 and greatest(montant_mensuel - least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel), 0) > 0
          then ceil(greatest(montant_mensuel - least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel), 0)::numeric / v_moyenne_jour)::integer
          else null
        end
      ) order by ordre_priorite, cree_le
    ), '[]')
  )
  into v_result
  from ordered;

  return coalesce(v_result, jsonb_build_object(
    'total_charges', 0, 'ca_mois', v_ca_mois,
    'jours_ecoules', v_jours_ecoules, 'moyenne_jour', v_moyenne_jour,
    'par_charge', '[]'::jsonb
  ));
end;
$fn$;

commit;

-- ============================================================
-- 031_fix_exiger_employe.sql
-- ============================================================
-- 031 - Correctif : surcharge exiger_employe(text, text)
-- Les migrations 029 (Achats) et 030 (Charges fixes) appellent
--   exiger_employe('manager', 'admin')  ← deux arguments text séparés
-- alors que la fonction originale (002) attend un seul tableau text[].
-- PostgreSQL ne trouve pas de surcharge et lève :
--   "function public.exiger_employe(unknown, unknown) does not exist"
--
-- Correction : ajouter la surcharge à deux paramètres qui délègue au tableau.
-- Idempotent. Aucune table modifiée. Pas de transaction nécessaire.

create or replace function public.exiger_employe(p_role1 text, p_role2 text)
returns public.utilisateurs
language sql
stable
security definer
set search_path = public
as $$
  select public.exiger_employe(array[p_role1, p_role2]);
$$;

revoke execute on function public.exiger_employe(text, text) from public, anon, authenticated;

-- ============================================================
-- 032_fix_charges_fixes_cree_le.sql
-- ============================================================
-- 032 - Correctif : colonne cree_le manquante dans charges_fixes
-- Si la table charges_fixes existait avant la migration 030,
-- le CREATE TABLE IF NOT EXISTS a été ignoré et cree_le n'a pas été ajoutée.
-- Le RPC stats_charges_fixes échoue alors avec :
--   "column cree_le does not exist"
-- Idempotent. Tout ou rien.

begin;

alter table public.charges_fixes
  add column if not exists cree_le timestamptz not null default now();

-- Recréer l'index qui référence cree_le (no-op s'il existe déjà)
create index if not exists idx_charges_fixes_restaurant
  on public.charges_fixes (restaurant_id, ordre_priorite, cree_le);

commit;

-- ============================================================
-- 033_fix_stats_charges_fixes.sql
-- ============================================================
-- 033 - Correctif : stats_charges_fixes ORDER BY id au lieu de cree_le
-- La fonction stats_charges_fixes référence cree_le dans son ORDER BY.
-- Si la table charges_fixes existait avant migration 030 sans cette colonne,
-- le RPC échoue même après l'avoir ajoutée (cache du plan).
-- Correctif : remplacer ORDER BY ... cree_le par ORDER BY ... id (PK, toujours présent).
-- Idempotent. Aucune table modifiée.

create or replace function public.stats_charges_fixes()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_restaurant_id uuid        := public.restaurant_courant();
  v_debut_mois    timestamptz := date_trunc('month', now());
  v_ca_mois       integer;
  v_jours_ecoules integer;
  v_moyenne_jour  integer;
  v_result        jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  select coalesce(sum(total_cfa), 0)::integer
  into   v_ca_mois
  from   public.commandes
  where  restaurant_id = v_restaurant_id
    and  encaisse_le  >= v_debut_mois
    and  statut       <> 'annulee';

  v_jours_ecoules := greatest(extract(day from now())::integer, 1);
  v_moyenne_jour  := v_ca_mois / v_jours_ecoules;

  with ordered as (
    select
      id, libelle, montant_mensuel, ordre_priorite,
      coalesce(
        sum(montant_mensuel) over (
          order by ordre_priorite, id
          rows between unbounded preceding and 1 preceding
        ), 0
      ) as cumul_avant
    from public.charges_fixes
    where restaurant_id = v_restaurant_id
  )
  select jsonb_build_object(
    'total_charges', coalesce((select sum(montant_mensuel) from public.charges_fixes where restaurant_id = v_restaurant_id), 0),
    'ca_mois',       v_ca_mois,
    'jours_ecoules', v_jours_ecoules,
    'moyenne_jour',  v_moyenne_jour,
    'par_charge', coalesce(jsonb_agg(
      jsonb_build_object(
        'id',              id,
        'libelle',         libelle,
        'montant_mensuel', montant_mensuel,
        'ordre_priorite',  ordre_priorite,
        'montant_couvert', least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel),
        'montant_restant', greatest(montant_mensuel - least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel), 0),
        'couverture_pct',  round(least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel)::numeric / montant_mensuel * 100),
        'jours_restants',  case
          when v_moyenne_jour > 0 and greatest(montant_mensuel - least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel), 0) > 0
          then ceil(greatest(montant_mensuel - least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel), 0)::numeric / v_moyenne_jour)::integer
          else null
        end
      ) order by ordre_priorite, id
    ), '[]')
  )
  into v_result
  from ordered;

  return coalesce(v_result, jsonb_build_object(
    'total_charges', 0, 'ca_mois', v_ca_mois,
    'jours_ecoules', v_jours_ecoules, 'moyenne_jour', v_moyenne_jour,
    'par_charge', '[]'::jsonb
  ));
end;
$fn$;

-- ============================================================
-- 034_fix_achats_cree_le.sql
-- ============================================================
-- 034 - Correctif : colonne cree_le manquante dans achats et categories_achats
-- Si ces tables existaient avant migration 029, CREATE TABLE IF NOT EXISTS les a ignorées
-- et cree_le n'a pas été ajoutée. Les RPCs échouent avec "column cree_le does not exist".
-- Idempotent. Tout ou rien.

begin;

alter table public.categories_achats
  add column if not exists cree_le timestamptz not null default now();

alter table public.achats
  add column if not exists cree_le timestamptz not null default now();

commit;

-- ============================================================
-- 035_fix_achats_schema_complet.sql
-- ============================================================
-- 035 - Correctif schéma complet : toutes les colonnes manquantes dans achats/categories_achats
-- Si ces tables existaient avant migration 029, plusieurs colonnes sont absentes.
-- Cette migration ajoute toutes les colonnes manquantes de façon idempotente.
-- Idempotent. Tout ou rien.

begin;

-- -----------------------------------------------------------------------
-- categories_achats : colonnes potentiellement manquantes
-- -----------------------------------------------------------------------
alter table public.categories_achats
  add column if not exists emoji      text        not null default '🛒',
  add column if not exists predefinies boolean     not null default false,
  add column if not exists cree_le    timestamptz not null default now();

-- Contrainte unique (si absente)
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'categories_achats_unique'
      and conrelid = 'public.categories_achats'::regclass
  ) then
    alter table public.categories_achats
      add constraint categories_achats_unique unique (restaurant_id, nom);
  end if;
end;
$$;

-- -----------------------------------------------------------------------
-- achats : colonnes potentiellement manquantes
-- -----------------------------------------------------------------------
alter table public.achats
  add column if not exists note      text,
  add column if not exists achete_le timestamptz not null default now(),
  add column if not exists cree_le   timestamptz not null default now();

-- Index (no-op s'il existe déjà)
create index if not exists idx_achats_restaurant
  on public.achats (restaurant_id, achete_le desc);

-- -----------------------------------------------------------------------
-- Initialiser les catégories prédéfinies pour les restaurants existants
-- (au cas où le trigger n'a pas pu tourner à cause du schéma incomplet)
-- -----------------------------------------------------------------------
do $$
declare v_id uuid;
begin
  for v_id in select id from public.restaurants loop
    insert into public.categories_achats (restaurant_id, nom, emoji, predefinies) values
      (v_id, 'Huile',             '🛢️', true),
      (v_id, 'Légumes et autres', '🥦',  true),
      (v_id, 'Spaghetti',         '🍝',  true),
      (v_id, 'Gaz',               '💨',  true),
      (v_id, 'Charbon',           '🪵',  true),
      (v_id, 'Serviettes',        '🧻',  true),
      (v_id, 'Œufs',             '🥚',  true),
      (v_id, 'Pain chawarma',     '🌯',  true),
      (v_id, 'Pain burger',       '🍔',  true),
      (v_id, 'Mayonnaise',        '🧴',  true)
    on conflict (restaurant_id, nom) do nothing;
  end loop;
end;
$$;

commit;

-- ============================================================
-- 036_fix_stats_achats.sql
-- ============================================================
-- 036 - Correctif : stats_achats "aggregate function calls cannot be nested"
-- jsonb_agg(jsonb_build_object(..., sum(...), count(...))) imbrique des agrégats.
-- Fix : isoler sum/count dans une sous-requête, puis jsonb_agg sur le résultat.
-- Idempotent. Aucune table modifiée.

create or replace function public.stats_achats()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_debut_semaine timestamptz := date_trunc('week',  now());
  v_debut_mois    timestamptz := date_trunc('month', now());
  v_debut         timestamptz := least(v_debut_semaine, v_debut_mois);
  v_result        jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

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
      -- Sous-requête : sum/count calculés d'abord, jsonb_agg ensuite
      select coalesce(jsonb_agg(d.row_data), '[]')
      from (
        select jsonb_build_object(
          'categorie_id',   c.id,
          'nom',            c.nom,
          'emoji',          c.emoji,
          'total_semaine',  coalesce(sum(a.montant) filter (where a.achete_le >= v_debut_semaine), 0),
          'total_mois',     coalesce(sum(a.montant) filter (where a.achete_le >= v_debut_mois),    0),
          'nombre_semaine', count(a.id)             filter (where a.achete_le >= v_debut_semaine),
          'nombre_mois',    count(a.id)             filter (where a.achete_le >= v_debut_mois)
        ) as row_data
        from public.categories_achats c
        left join public.achats a
          on a.categorie_id = c.id
          and a.restaurant_id = public.restaurant_courant()
          and a.achete_le >= v_debut
        where c.restaurant_id = public.restaurant_courant()
        group by c.id, c.nom, c.emoji
      ) d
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

-- ============================================================
-- 037_lister_achats_annee.sql
-- ============================================================
-- 037 - Nouveau RPC lister_achats_annee pour la refonte du module Achats
-- Retourne tous les achats de l'année courante avec infos catégorie.
-- Le filtrage par période (aujourd'hui, semaine, mois, perso) se fait côté Flutter.
-- Idempotent. Aucune table modifiée.

create or replace function public.lister_achats_annee()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',        a.id,
      'nom',       c.nom,
      'emoji',     c.emoji,
      'montant',   a.montant,
      'note',      a.note,
      'achete_le', a.achete_le
    ) order by a.achete_le desc)
    from public.achats a
    join public.categories_achats c on c.id = a.categorie_id
    where a.restaurant_id = public.restaurant_courant()
      and a.achete_le >= date_trunc('year', now())
  ), '[]'::jsonb);
end;
$fn$;

-- ============================================================
-- 038_seed_categories_achats.sql
-- ============================================================
-- 038 - Insertion forcée des catégories par défaut (achats)
-- Exécute directement l'insert pour tous les restaurants existants,
-- avec upsert sur (restaurant_id, nom) pour être idempotent.
-- À appliquer si les catégories n'apparaissent pas dans le formulaire.

do $$
declare v_id uuid;
begin
  for v_id in select id from public.restaurants loop
    -- S'assurer que les colonnes existent avant d'insérer
    insert into public.categories_achats
      (restaurant_id, nom, emoji, predefinies)
    values
      (v_id, 'Huile',             '🛢️', true),
      (v_id, 'Légumes et autres', '🥦',  true),
      (v_id, 'Spaghetti',         '🍝',  true),
      (v_id, 'Gaz',               '💨',  true),
      (v_id, 'Charbon',           '🪵',  true),
      (v_id, 'Papier de table',   '🧻',  true),
      (v_id, 'Oeufs',             '🥚',  true),
      (v_id, 'Pain chawarma',     '🌯',  true),
      (v_id, 'Pain burger',       '🍔',  true),
      (v_id, 'Mayonnaise',        '🧴',  true)
    on conflict (restaurant_id, nom) do update
      set emoji      = excluded.emoji,
          predefinies = true;
  end loop;
end;
$$;

-- ============================================================
-- 039_rebuild_achats.sql
-- ============================================================
-- 039 - Rebuild complet du module Achats
-- Supprime et recrée tables + fonctions depuis zéro.
-- Toutes les RPCs utilisent exiger_employe(array[...]) (syntaxe correcte).
-- stats_achats sans agrégat imbriqué. lister_achats_annee inclus.

begin;

-- -----------------------------------------------------------------------
-- 1. Nettoyage
-- -----------------------------------------------------------------------
drop trigger   if exists trg_init_categories_achats            on public.restaurants;
drop function  if exists public._trigger_init_categories_achats()      cascade;
drop function  if exists public._init_categories_achats(uuid)          cascade;
drop function  if exists public.lister_achats_annee()                  cascade;
drop function  if exists public.stats_achats()                         cascade;
drop function  if exists public.supprimer_achat(uuid)                  cascade;
drop function  if exists public.enregistrer_achat(uuid,integer,text,timestamptz) cascade;
drop function  if exists public.supprimer_categorie_achat(uuid)        cascade;
drop function  if exists public.enregistrer_categorie_achat(uuid,text,text) cascade;
drop function  if exists public.lister_categories_achats()             cascade;
drop table     if exists public.achats             cascade;
drop table     if exists public.categories_achats  cascade;

-- -----------------------------------------------------------------------
-- 2. Tables
-- -----------------------------------------------------------------------
create table public.categories_achats (
  id            uuid        primary key default gen_random_uuid(),
  restaurant_id uuid        not null references public.restaurants(id) on delete cascade,
  nom           text        not null check (char_length(trim(nom)) >= 2),
  emoji         text        not null default '🛒',
  predefinies   boolean     not null default false,
  cree_le       timestamptz not null default now(),
  unique (restaurant_id, nom)
);

create table public.achats (
  id            uuid        primary key default gen_random_uuid(),
  restaurant_id uuid        not null references public.restaurants(id) on delete cascade,
  categorie_id  uuid        not null references public.categories_achats(id) on delete restrict,
  montant       integer     not null check (montant > 0),
  note          text,
  achete_le     timestamptz not null default now(),
  cree_le       timestamptz not null default now()
);

create index idx_achats_restaurant on public.achats (restaurant_id, achete_le desc);

-- -----------------------------------------------------------------------
-- 3. RLS
-- -----------------------------------------------------------------------
alter table public.categories_achats enable row level security;
alter table public.achats            enable row level security;

create policy bik_categories_achats on public.categories_achats
  for all to authenticated
  using  (restaurant_id = public.restaurant_courant())
  with check (restaurant_id = public.restaurant_courant());

create policy bik_achats on public.achats
  for all to authenticated
  using  (restaurant_id = public.restaurant_courant())
  with check (restaurant_id = public.restaurant_courant());

-- -----------------------------------------------------------------------
-- 4. Catégories par défaut
-- -----------------------------------------------------------------------
create function public._init_categories_achats(p_restaurant_id uuid)
returns void language plpgsql security definer set search_path = public as $fn$
begin
  insert into public.categories_achats (restaurant_id, nom, emoji, predefinies) values
    (p_restaurant_id, 'Huile',             '🛢️', true),
    (p_restaurant_id, 'Légumes et autres', '🥦',  true),
    (p_restaurant_id, 'Spaghetti',         '🍝',  true),
    (p_restaurant_id, 'Gaz',               '💨',  true),
    (p_restaurant_id, 'Charbon',           '🪵',  true),
    (p_restaurant_id, 'Papier de table',   '🧻',  true),
    (p_restaurant_id, 'Oeufs',             '🥚',  true),
    (p_restaurant_id, 'Pain chawarma',     '🌯',  true),
    (p_restaurant_id, 'Pain burger',       '🍔',  true),
    (p_restaurant_id, 'Mayonnaise',        '🧴',  true)
  on conflict (restaurant_id, nom) do nothing;
end;
$fn$;

revoke execute on function public._init_categories_achats(uuid) from public, anon, authenticated;

-- Trigger pour les futurs restaurants
create function public._trigger_init_categories_achats()
returns trigger language plpgsql security definer set search_path = public as $fn$
begin
  perform public._init_categories_achats(new.id);
  return new;
end;
$fn$;

revoke execute on function public._trigger_init_categories_achats() from public, anon, authenticated;

create trigger trg_init_categories_achats
  after insert on public.restaurants for each row
  execute function public._trigger_init_categories_achats();

-- Initialiser pour les restaurants déjà en base
do $seed$
declare v_id uuid;
begin
  for v_id in select id from public.restaurants loop
    perform public._init_categories_achats(v_id);
  end loop;
end;
$seed$;

-- -----------------------------------------------------------------------
-- 5. RPCs
-- -----------------------------------------------------------------------

-- Lister les catégories (prédéfinies d'abord, puis par nom)
create function public.lister_categories_achats()
returns table (id uuid, nom text, emoji text, predefinies boolean)
language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  return query
    select c.id, c.nom, c.emoji, c.predefinies
    from   public.categories_achats c
    where  c.restaurant_id = public.restaurant_courant()
    order  by c.predefinies desc, c.nom;
end;
$fn$;

revoke execute on function public.lister_categories_achats() from public, anon, authenticated;
grant  execute on function public.lister_categories_achats() to   authenticated;

-- Créer ou modifier une catégorie personnalisée
create function public.enregistrer_categorie_achat(
  p_id    uuid    default null,
  p_nom   text    default '',
  p_emoji text    default '🛒'
) returns uuid language plpgsql security definer set search_path = public as $fn$
declare v_id uuid;
begin
  perform public.exiger_employe(array['manager', 'admin']);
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

revoke execute on function public.enregistrer_categorie_achat(uuid, text, text) from public, anon, authenticated;
grant  execute on function public.enregistrer_categorie_achat(uuid, text, text) to   authenticated;

-- Supprimer une catégorie personnalisée (bloqué si des achats y existent)
create function public.supprimer_categorie_achat(p_id uuid)
returns text language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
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

revoke execute on function public.supprimer_categorie_achat(uuid) from public, anon, authenticated;
grant  execute on function public.supprimer_categorie_achat(uuid) to   authenticated;

-- Enregistrer un achat
create function public.enregistrer_achat(
  p_categorie_id uuid,
  p_montant      integer,
  p_note         text        default null,
  p_achete_le    timestamptz default now()
) returns uuid language plpgsql security definer set search_path = public as $fn$
declare v_id uuid;
begin
  perform public.exiger_employe(array['manager', 'admin']);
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

revoke execute on function public.enregistrer_achat(uuid, integer, text, timestamptz) from public, anon, authenticated;
grant  execute on function public.enregistrer_achat(uuid, integer, text, timestamptz) to   authenticated;

-- Supprimer un achat
create function public.supprimer_achat(p_id uuid)
returns text language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  delete from public.achats
   where id = p_id and restaurant_id = public.restaurant_courant();
  return 'supprime';
end;
$fn$;

revoke execute on function public.supprimer_achat(uuid) from public, anon, authenticated;
grant  execute on function public.supprimer_achat(uuid) to   authenticated;

-- Tous les achats de l'année (filtrage par période côté Flutter)
create function public.lister_achats_annee()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',        a.id,
      'nom',       c.nom,
      'emoji',     c.emoji,
      'montant',   a.montant,
      'note',      a.note,
      'achete_le', a.achete_le
    ) order by a.achete_le desc)
    from  public.achats a
    join  public.categories_achats c on c.id = a.categorie_id
    where a.restaurant_id = public.restaurant_courant()
      and a.achete_le >= date_trunc('year', now())
  ), '[]'::jsonb);
end;
$fn$;

revoke execute on function public.lister_achats_annee() from public, anon, authenticated;
grant  execute on function public.lister_achats_annee() to   authenticated;

-- Statistiques achats — sans agrégat imbriqué
create function public.stats_achats()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_debut_semaine timestamptz := date_trunc('week',  now());
  v_debut_mois    timestamptz := date_trunc('month', now());
  v_debut         timestamptz := least(v_debut_semaine, v_debut_mois);
  v_result        jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);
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
      -- Sous-requête pour éviter l'agrégat imbriqué jsonb_agg(sum(...))
      select coalesce(jsonb_agg(d.row_data), '[]')
        from (
          select jsonb_build_object(
            'categorie_id',   c.id,
            'nom',            c.nom,
            'emoji',          c.emoji,
            'total_semaine',  coalesce(sum(a.montant) filter (where a.achete_le >= v_debut_semaine), 0),
            'total_mois',     coalesce(sum(a.montant) filter (where a.achete_le >= v_debut_mois),    0),
            'nombre_semaine', count(a.id)             filter (where a.achete_le >= v_debut_semaine),
            'nombre_mois',    count(a.id)             filter (where a.achete_le >= v_debut_mois)
          ) as row_data
          from  public.categories_achats c
          left join public.achats a
            on  a.categorie_id  = c.id
            and a.restaurant_id = public.restaurant_courant()
            and a.achete_le    >= v_debut
          where c.restaurant_id = public.restaurant_courant()
          group by c.id, c.nom, c.emoji
        ) d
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
        from  public.achats a
        join  public.categories_achats c on c.id = a.categorie_id
       where  a.restaurant_id = public.restaurant_courant()
         and  a.achete_le    >= v_debut
    )
  ) into v_result;
  return v_result;
end;
$fn$;

revoke execute on function public.stats_achats() from public, anon, authenticated;
grant  execute on function public.stats_achats() to   authenticated;

commit;

-- ============================================================
-- 040_achats_dans_tableau_bord.sql
-- ============================================================
-- 040 - Intègre total_achats_jour dans tableau_bord_jour
-- Permet d'afficher le solde espèces estimé après déduction des achats du jour.

create or replace function public.tableau_bord_jour()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_debut timestamptz := date_trunc('day', now());
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  with
  jour as (
    select c.* from public.commandes c
    where c.restaurant_id = v.restaurant_id and c.created_at >= v_debut
  ),
  enc as (
    select c.* from public.commandes c
    where c.restaurant_id = v.restaurant_id
    and c.encaisse_le >= v_debut
    and c.statut <> 'annulee'
  ),
  attente as (
    select c.* from public.commandes c
    where c.restaurant_id = v.restaurant_id
    and c.encaisse_le is null
    and c.statut <> 'annulee'
  )
  select jsonb_build_object(
    'ca_encaisse', round(coalesce((select sum(total_cfa) from enc), 0))::bigint,
    'nb_encaissees', (select count(*) from enc),
    'nb_commandes', (select count(*) from jour where statut <> 'annulee'),
    'nb_en_cuisine', (select count(*) from jour where statut in ('en_attente', 'en_cuisine')),
    'nb_annulees', (select count(*) from jour where statut = 'annulee'),
    'montant_annule', round(coalesce((select sum(total_cfa) from jour where statut = 'annulee'), 0))::bigint,
    'nb_a_encaisser', (select count(*) from attente),
    'montant_a_encaisser', round(coalesce((select sum(total_cfa) from attente), 0))::bigint,
    'total_achats_jour', coalesce((
      select sum(montant) from public.achats
      where restaurant_id = v.restaurant_id
        and achete_le >= v_debut
    ), 0)::bigint,
    'par_activite', coalesce((
      select jsonb_agg(jsonb_build_object('activite', a.nom, 'montant', round(coalesce(t.m, 0))::bigint)
                       order by coalesce(t.m, 0) desc, a.nom)
      from public.me_activites a
      left join (
        select p.activite_id, sum(lc.quantite * lc.prix_unitaire_cfa) as m
        from enc
        join public.lignes_commande lc on lc.commande_id = enc.id
        join public.produits p on p.id = lc.produit_id
        group by p.activite_id
      ) t on t.activite_id = a.id
      where a.restaurant_id = v.restaurant_id
    ), '[]'::jsonb),
    'par_mode', coalesce((
      select jsonb_agg(jsonb_build_object('mode', t.mode_paiement, 'montant', round(t.m)::bigint, 'nombre', t.n)
                       order by t.m desc)
      from (
        select enc.mode_paiement, sum(enc.total_cfa) as m, count(*) as n
        from enc group by enc.mode_paiement
      ) t
    ), '[]'::jsonb),
    'par_serveuse', coalesce((
      select jsonb_agg(jsonb_build_object('serveuse', t.nom, 'montant', round(t.m)::bigint, 'nombre', t.n)
                       order by t.m desc)
      from (
        select coalesce(u.nom, '?') as nom, sum(enc.total_cfa) as m, count(*) as n
        from enc left join public.utilisateurs u on u.id = enc.cree_par_id
        group by u.nom
      ) t
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

-- ============================================================
-- 041_prix_achat_article.sql
-- ============================================================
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

-- ============================================================
-- 042_analyse_benefices.sql
-- ============================================================
-- 042 : Analyse des bénéfices par produit et par catégorie
-- Nouvelle fonction analyse_benefices(debut, fin)
-- Prerequis : migration 041 (prix_achat sur produits).

begin;

-- Calcul sur les commandes validées (non annulées) :
--   CA = prix_unitaire_cfa réel de la ligne (immunisé contre les changements de tarif)
--   Coût = prix_achat actuel du produit * quantité
--   Bénéfice = CA - Coût
create or replace function public.analyse_benefices(
  p_debut timestamptz,
  p_fin   timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v          public.utilisateurs%rowtype;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if p_debut is null or p_fin is null or p_fin <= p_debut or p_fin - p_debut > interval '400 days' then
    raise exception 'PERIODE_INVALIDE';
  end if;

  with ventes as (
    select
      lc.produit_id,
      p.nom             as produit,
      a.nom             as categorie,
      a.poste_preparation as poste,
      sum(lc.quantite)::int                                      as quantite,
      round(sum(lc.quantite * lc.prix_unitaire_cfa))::bigint     as ca,
      round(sum(lc.quantite * coalesce(p.prix_achat, 0)))::bigint as cout,
      round(sum(lc.quantite * (lc.prix_unitaire_cfa - coalesce(p.prix_achat, 0))))::bigint as benefice
    from public.commandes c
    join public.lignes_commande lc on lc.commande_id = c.id
    join public.produits         p  on p.id           = lc.produit_id
    join public.me_activites     a  on a.id           = p.activite_id
    where c.restaurant_id = v.restaurant_id
    and   c.created_at   >= p_debut
    and   c.created_at   <  p_fin
    and   c.statut       <> 'annulee'
    group by lc.produit_id, p.nom, a.nom, a.poste_preparation
  )
  select jsonb_build_object(

    -- KPIs globaux
    'resume', jsonb_build_object(
      'ca_total',       coalesce(sum(ca),       0),
      'cout_total',     coalesce(sum(cout),      0),
      'benefice_total', coalesce(sum(benefice),  0),
      'marge_moyenne',  case when coalesce(sum(ca), 0) = 0 then 0
                             else round(coalesce(sum(benefice), 0) * 100.0 / sum(ca))
                        end
    ),

    -- Détail par produit (trié bénéfice décroissant)
    'par_produit', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'produit',    v2.produit,
          'categorie',  v2.categorie,
          'poste',      v2.poste,
          'quantite',   v2.quantite,
          'ca',         v2.ca,
          'cout',       v2.cout,
          'benefice',   v2.benefice,
          'marge_pct',  case when v2.ca = 0 then 0
                             else round(v2.benefice * 100.0 / v2.ca) end
        )
        order by v2.benefice desc, v2.ca desc
      )
      from ventes v2
    ), '[]'::jsonb),

    -- Synthèse par catégorie
    'par_categorie', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'categorie',  cat,
          'poste',      poste,
          'quantite',   sum_q,
          'ca',         sum_ca,
          'cout',       sum_cout,
          'benefice',   sum_b,
          'marge_pct',  case when sum_ca = 0 then 0
                             else round(sum_b * 100.0 / sum_ca) end,
          'nb_produits', nb_p
        )
        order by sum_b desc
      )
      from (
        select
          categorie as cat,
          poste,
          sum(quantite)::int    as sum_q,
          sum(ca)::bigint       as sum_ca,
          sum(cout)::bigint     as sum_cout,
          sum(benefice)::bigint as sum_b,
          count(*)::int         as nb_p
        from ventes
        group by categorie, poste
      ) cats
    ), '[]'::jsonb)

  )
  into v_resultat
  from ventes;

  return v_resultat;
end;
$fn$;

revoke execute on function public.analyse_benefices(timestamptz, timestamptz) from public, anon;
grant  execute on function public.analyse_benefices(timestamptz, timestamptz) to authenticated;

commit;

-- ============================================================
-- 043_stats_financieres_periodes.sql
-- ============================================================
-- 043 - Synthèse financière multi-périodes
-- Un seul appel retourne bénéfices nets + achats réels pour
-- aujourd'hui, le mois en cours et l'année en cours.
-- Prerequis : migrations 029 (achats), 041 (prix_achat sur produits).

begin;

create or replace function public.stats_financieres_periodes()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_now        timestamptz := now();
  v_debut_jour  timestamptz := date_trunc('day',   v_now at time zone 'UTC');
  v_debut_mois  timestamptz := date_trunc('month', v_now);
  v_debut_annee timestamptz := date_trunc('year',  v_now);
  v_res jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  -- Bénéfice = CA réel (prix vendu × qté) - coût imputé (prix_achat × qté)
  -- CA tiré de lignes_commande.prix_unitaire_cfa (prix historique, immunisé aux
  -- changements catalogue). Coût tiré de produits.prix_achat (valeur courante).
  select jsonb_build_object(
    'benefice_jour', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = public.restaurant_courant()
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_jour
    ), 0)::bigint,

    'benefice_mois', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = public.restaurant_courant()
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_mois
    ), 0)::bigint,

    'benefice_annee', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = public.restaurant_courant()
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_annee
    ), 0)::bigint,

    -- Achats réels (dépenses fournisseurs enregistrées dans le module Achats)
    'achats_jour', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = public.restaurant_courant()
        and  achete_le >= v_debut_jour
    ), 0)::bigint,

    'achats_mois', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = public.restaurant_courant()
        and  achete_le >= v_debut_mois
    ), 0)::bigint,

    'achats_annee', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = public.restaurant_courant()
        and  achete_le >= v_debut_annee
    ), 0)::bigint
  ) into v_res;

  return v_res;
end;
$fn$;

revoke execute on function public.stats_financieres_periodes() from public, anon;
grant  execute on function public.stats_financieres_periodes() to   authenticated;

commit;

-- ============================================================
-- 044_solde_ca_dans_stats.sql
-- ============================================================
-- 044 - Ajout du CA par période dans stats_financieres_periodes()
-- Permet de calculer le Solde net (CA - Achats) sans appel supplémentaire.

begin;

create or replace function public.stats_financieres_periodes()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_now         timestamptz := now();
  v_debut_jour  timestamptz := date_trunc('day',   v_now at time zone 'UTC');
  v_debut_mois  timestamptz := date_trunc('month', v_now);
  v_debut_annee timestamptz := date_trunc('year',  v_now);
  v_res jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  select jsonb_build_object(
    -- CA facturé (prix historique × quantité, commandes non annulées)
    'ca_jour', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = public.restaurant_courant()
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_jour
    ), 0)::bigint,

    'ca_mois', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = public.restaurant_courant()
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_mois
    ), 0)::bigint,

    'ca_annee', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = public.restaurant_courant()
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_annee
    ), 0)::bigint,

    -- Bénéfice net imputé (CA - coût catalogue)
    'benefice_jour', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = public.restaurant_courant()
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_jour
    ), 0)::bigint,

    'benefice_mois', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = public.restaurant_courant()
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_mois
    ), 0)::bigint,

    'benefice_annee', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = public.restaurant_courant()
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_annee
    ), 0)::bigint,

    -- Achats fournisseurs réels (module Achats)
    'achats_jour', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = public.restaurant_courant()
        and  achete_le >= v_debut_jour
    ), 0)::bigint,

    'achats_mois', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = public.restaurant_courant()
        and  achete_le >= v_debut_mois
    ), 0)::bigint,

    'achats_annee', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = public.restaurant_courant()
        and  achete_le >= v_debut_annee
    ), 0)::bigint
  ) into v_res;

  return v_res;
end;
$fn$;

revoke execute on function public.stats_financieres_periodes() from public, anon;
grant  execute on function public.stats_financieres_periodes() to   authenticated;

commit;

-- ============================================================
-- 045_rapport_mensuel.sql
-- ============================================================
-- 045 - Rapport mensuel : CA, achats par catégorie, charges fixes, bénéfice net
-- Utilisé par le module « Rapport mensuel » pour la génération PDF / email comptable.

begin;

create or replace function public.rapport_mensuel(
  p_annee         int,
  p_mois          int,
  p_restaurant_id uuid default null
)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_rest_id  uuid;
  v_debut    date;
  v_fin      date;
  v_result   jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  -- Admin peut passer un restaurant_id explicite ; manager utilise le sien.
  v_rest_id := coalesce(p_restaurant_id, public.restaurant_courant());

  v_debut := make_date(p_annee, p_mois, 1);
  v_fin   := v_debut + interval '1 month';

  select jsonb_build_object(
    'annee',           p_annee,
    'mois',            p_mois,
    'restaurant_nom',  (select nom from public.restaurants where id = v_rest_id),

    -- ── Chiffre d'affaires ───────────────────────────────────────────────
    'ca', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at::date >= v_debut
        and  c.created_at::date <  v_fin
    ), 0)::bigint,

    'nb_commandes', coalesce((
      select count(distinct c.id)
      from   public.commandes c
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at::date >= v_debut
        and  c.created_at::date <  v_fin
    ), 0)::bigint,

    -- ── Achats fournisseurs ──────────────────────────────────────────────
    'achats_total', coalesce((
      select sum(a.montant)
      from   public.achats a
      where  a.restaurant_id = v_rest_id
        and  a.achete_le >= v_debut
        and  a.achete_le <  v_fin
    ), 0)::bigint,

    'achats_par_categorie', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'nom',     ca.nom,
          'emoji',   ca.emoji,
          'montant', s.total
        ) order by s.total desc
      )
      from (
        select a.categorie_id, sum(a.montant) as total
        from   public.achats a
        where  a.restaurant_id = v_rest_id
          and  a.achete_le >= v_debut
          and  a.achete_le <  v_fin
        group by a.categorie_id
      ) s
      join public.categories_achats ca on ca.id = s.categorie_id
    ), '[]'::jsonb),

    -- ── Charges fixes ────────────────────────────────────────────────────
    'charges_fixes', coalesce((
      select sum(cf.montant_mensuel)
      from   public.charges_fixes cf
      where  cf.restaurant_id = v_rest_id
    ), 0)::bigint,

    'charges_detail', coalesce((
      select jsonb_agg(
        jsonb_build_object('libelle', cf.libelle, 'montant', cf.montant_mensuel)
        order by cf.ordre_priorite
      )
      from public.charges_fixes cf
      where cf.restaurant_id = v_rest_id
    ), '[]'::jsonb)

  ) into v_result;

  -- Calculs dérivés (évite la duplication côté client).
  return v_result || jsonb_build_object(
    'benefice_net', (v_result->>'ca')::bigint
                  - (v_result->>'achats_total')::bigint
                  - (v_result->>'charges_fixes')::bigint,
    'solde',        (v_result->>'ca')::bigint
                  - (v_result->>'achats_total')::bigint
  );
end;
$fn$;

revoke execute on function public.rapport_mensuel(int, int, uuid) from public, anon;
grant  execute on function public.rapport_mensuel(int, int, uuid) to   authenticated;

commit;

-- ============================================================
-- 046_tendances_30j.sql
-- ============================================================
-- 046 - Tendances sur 30 jours glissants : CA, achats, bénéfice net par jour
-- Alimente les courbes de tendance du tableau de bord manager.

begin;

create or replace function public.tendances_30j()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_rest_id uuid;
  v_debut   date := current_date - 29;
begin
  perform public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.restaurant_courant();

  return coalesce(
    (
      select jsonb_agg(
        jsonb_build_object(
          'jour',      to_char(g.jour, 'YYYY-MM-DD'),
          'ca',        coalesce(ca.total,  0),
          'achats',    coalesce(ach.total, 0),
          'benefice',  coalesce(ben.total, 0)
        ) order by g.jour
      )
      from generate_series(v_debut, current_date, '1 day'::interval) g(jour)

      left join lateral (
        select sum(lc.prix_unitaire_cfa * lc.quantite) as total
        from   public.commandes c
        join   public.lignes_commande lc on lc.commande_id = c.id
        where  c.restaurant_id = v_rest_id
          and  c.statut <> 'annulee'
          and  c.created_at::date = g.jour::date
      ) ca on true

      left join lateral (
        select sum(a.montant) as total
        from   public.achats a
        where  a.restaurant_id = v_rest_id
          and  a.achete_le = g.jour::date
      ) ach on true

      left join lateral (
        select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite) as total
        from   public.commandes c
        join   public.lignes_commande lc on lc.commande_id = c.id
        join   public.produits p          on p.id = lc.produit_id
        where  c.restaurant_id = v_rest_id
          and  c.statut <> 'annulee'
          and  c.created_at::date = g.jour::date
      ) ben on true
    ),
    '[]'::jsonb
  );
end;
$fn$;

revoke execute on function public.tendances_30j() from public, anon;
grant  execute on function public.tendances_30j() to   authenticated;

commit;

-- ============================================================
-- 047_multi_restaurant_manager.sql
-- ============================================================
-- 047 - Multi-restaurant pour manager
-- Permet à un manager d'accéder à plusieurs établissements via
-- un tableau de bord sélectif. L'admin peut accorder/révoquer les accès.
-- Toutes les fonctions analytiques reçoivent désormais p_restaurant_id uuid DEFAULT NULL :
--   NULL  => l'établissement propre de l'utilisateur (comportement d'avant)
--   valeur => l'établissement demandé (vérifié que l'utilisateur y a accès)

begin;

-- ── Table des accès multi-restaurant ─────────────────────────────────────────

create table if not exists public.acces_restaurants (
  id             uuid primary key default gen_random_uuid(),
  utilisateur_id uuid not null references public.utilisateurs(id) on delete cascade,
  restaurant_id  uuid not null references public.restaurants(id)  on delete cascade,
  cree_le        timestamptz not null default now(),
  unique (utilisateur_id, restaurant_id)
);

alter table public.acces_restaurants enable row level security;

-- Un manager peut lire ses propres accès ; les admins les gèrent.
create policy acces_lecture on public.acces_restaurants
  for select using (utilisateur_id = (select public.utilisateur_courant()));

-- ── Fonction utilitaire : liste des restaurant_id accessibles ─────────────────

create or replace function public.mes_restaurants_ids()
returns setof uuid
language sql stable security definer set search_path = public as $$
  -- L'établissement propre de l'utilisateur connecté
  select restaurant_id from public.utilisateurs
  where id = public.utilisateur_courant()
  union
  -- Les accès supplémentaires accordés par l'admin
  select restaurant_id from public.acces_restaurants
  where utilisateur_id = public.utilisateur_courant();
$$;

revoke execute on function public.mes_restaurants_ids() from public, anon;
grant  execute on function public.mes_restaurants_ids() to   authenticated;

-- ── RPC : liste des restaurants accessibles (pour le switcher Flutter) ────────

create or replace function public.mes_restaurants_accessibles()
returns jsonb
language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'nom', r.nom) order by r.nom)
    from public.restaurants r
    where r.id in (select public.mes_restaurants_ids())
  ), '[]'::jsonb);
end;
$fn$;

revoke execute on function public.mes_restaurants_accessibles() from public, anon;
grant  execute on function public.mes_restaurants_accessibles() to   authenticated;

-- ── RPC admin : accorder / révoquer l'accès ───────────────────────────────────

create or replace function public.accorder_acces_restaurant(
  p_utilisateur_id uuid,
  p_restaurant_id  uuid
) returns void
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['admin']);
  insert into public.acces_restaurants (utilisateur_id, restaurant_id)
  values (p_utilisateur_id, p_restaurant_id)
  on conflict do nothing;
end;
$fn$;

create or replace function public.revoquer_acces_restaurant(
  p_utilisateur_id uuid,
  p_restaurant_id  uuid
) returns void
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['admin']);
  delete from public.acces_restaurants
  where utilisateur_id = p_utilisateur_id and restaurant_id = p_restaurant_id;
end;
$fn$;

revoke execute on function public.accorder_acces_restaurant(uuid,uuid) from public, anon;
revoke execute on function public.revoquer_acces_restaurant(uuid,uuid)  from public, anon;
grant  execute on function public.accorder_acces_restaurant(uuid,uuid) to authenticated;
grant  execute on function public.revoquer_acces_restaurant(uuid,uuid)  to authenticated;

-- ── tableau_bord_jour(p_restaurant_id uuid DEFAULT NULL) ─────────────────────

create or replace function public.tableau_bord_jour(
  p_restaurant_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_debut  timestamptz := date_trunc('day', now());
  v_resultat jsonb;
begin
  v         := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := coalesce(p_restaurant_id, v.restaurant_id);

  -- Vérifier que l'utilisateur a accès à cet établissement
  if v_rest_id <> v.restaurant_id then
    if not exists (
      select 1 from public.acces_restaurants
      where utilisateur_id = v.id and restaurant_id = v_rest_id
    ) and v.role <> 'admin' then
      raise exception 'Accès refusé à cet établissement';
    end if;
  end if;

  with
  jour as (
    select c.* from public.commandes c
    where c.restaurant_id = v_rest_id and c.created_at >= v_debut
  ),
  enc as (
    select c.* from public.commandes c
    where c.restaurant_id = v_rest_id
    and c.encaisse_le >= v_debut
    and c.statut <> 'annulee'
  ),
  attente as (
    select c.* from public.commandes c
    where c.restaurant_id = v_rest_id
    and c.encaisse_le is null
    and c.statut <> 'annulee'
  )
  select jsonb_build_object(
    'ca_encaisse', round(coalesce((select sum(total_cfa) from enc), 0))::bigint,
    'nb_encaissees', (select count(*) from enc),
    'nb_commandes', (select count(*) from jour where statut <> 'annulee'),
    'nb_en_cuisine', (select count(*) from jour where statut in ('en_attente', 'en_cuisine')),
    'nb_annulees', (select count(*) from jour where statut = 'annulee'),
    'montant_annule', round(coalesce((select sum(total_cfa) from jour where statut = 'annulee'), 0))::bigint,
    'nb_a_encaisser', (select count(*) from attente),
    'montant_a_encaisser', round(coalesce((select sum(total_cfa) from attente), 0))::bigint,
    'par_activite', coalesce((
      select jsonb_agg(jsonb_build_object('activite', a.nom, 'montant', round(coalesce(t.m, 0))::bigint)
                       order by coalesce(t.m, 0) desc, a.nom)
      from public.me_activites a
      left join (
        select p.activite_id, sum(lc.quantite * lc.prix_unitaire_cfa) as m
        from enc
        join public.lignes_commande lc on lc.commande_id = enc.id
        join public.produits p on p.id = lc.produit_id
        group by p.activite_id
      ) t on t.activite_id = a.id
      where a.restaurant_id = v_rest_id
    ), '[]'::jsonb),
    'par_mode', coalesce((
      select jsonb_agg(jsonb_build_object('mode', t.mode_paiement, 'montant', round(t.m)::bigint, 'nombre', t.n)
                       order by t.m desc)
      from (
        select enc.mode_paiement, sum(enc.total_cfa) as m, count(*) as n
        from enc group by enc.mode_paiement
      ) t
    ), '[]'::jsonb),
    'par_serveuse', coalesce((
      select jsonb_agg(jsonb_build_object('serveuse', t.nom, 'montant', round(t.m)::bigint, 'nombre', t.n)
                       order by t.m desc)
      from (
        select coalesce(u.nom, '?') as nom, sum(enc.total_cfa) as m, count(*) as n
        from enc left join public.utilisateurs u on u.id = enc.cree_par_id
        group by u.nom
      ) t
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

revoke execute on function public.tableau_bord_jour(uuid) from public, anon;
grant  execute on function public.tableau_bord_jour(uuid) to   authenticated;

-- ── stats_financieres_periodes(p_restaurant_id uuid DEFAULT NULL) ─────────────

create or replace function public.stats_financieres_periodes(
  p_restaurant_id uuid default null
)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_now         timestamptz := now();
  v_debut_jour  timestamptz := date_trunc('day',   v_now at time zone 'UTC');
  v_debut_mois  timestamptz := date_trunc('month', v_now);
  v_debut_annee timestamptz := date_trunc('year',  v_now);
  v_rest_id     uuid;
  v_res jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);
  v_rest_id := coalesce(p_restaurant_id, public.restaurant_courant());

  select jsonb_build_object(
    'ca_jour', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_jour
    ), 0)::bigint,
    'ca_mois', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_mois
    ), 0)::bigint,
    'ca_annee', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_annee
    ), 0)::bigint,
    'benefice_jour', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_jour
    ), 0)::bigint,
    'benefice_mois', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_mois
    ), 0)::bigint,
    'benefice_annee', coalesce((
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at >= v_debut_annee
    ), 0)::bigint,
    'achats_jour', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = v_rest_id
        and  achete_le >= v_debut_jour
    ), 0)::bigint,
    'achats_mois', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = v_rest_id
        and  achete_le >= v_debut_mois
    ), 0)::bigint,
    'achats_annee', coalesce((
      select sum(montant) from public.achats
      where  restaurant_id = v_rest_id
        and  achete_le >= v_debut_annee
    ), 0)::bigint
  ) into v_res;

  return v_res;
end;
$fn$;

revoke execute on function public.stats_financieres_periodes(uuid) from public, anon;
grant  execute on function public.stats_financieres_periodes(uuid) to   authenticated;

-- ── tendances_30j(p_restaurant_id uuid DEFAULT NULL) ─────────────────────────

create or replace function public.tendances_30j(
  p_restaurant_id uuid default null
)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v_rest_id uuid;
begin
  perform public.exiger_employe(array['manager', 'admin']);
  v_rest_id := coalesce(p_restaurant_id, public.restaurant_courant());

  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'jour',     to_char(s.jour, 'YYYY-MM-DD'),
        'ca',       coalesce(ca.v,  0),
        'achats',   coalesce(ach.v, 0),
        'benefice', coalesce(ben.v, 0)
      )
      order by s.jour
    )
    from generate_series(
      current_date - 29, current_date, '1 day'::interval
    ) s(jour)
    left join lateral (
      select sum(lc.prix_unitaire_cfa * lc.quantite) as v
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at::date = s.jour
    ) ca  on true
    left join lateral (
      select sum(montant) as v
      from   public.achats
      where  restaurant_id = v_rest_id
        and  achete_le::date = s.jour
    ) ach on true
    left join lateral (
      select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite) as v
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      join   public.produits p          on p.id = lc.produit_id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at::date = s.jour
    ) ben on true
  ), '[]'::jsonb);
end;
$fn$;

revoke execute on function public.tendances_30j(uuid) from public, anon;
grant  execute on function public.tendances_30j(uuid) to   authenticated;

commit;

-- ============================================================
-- 048_alertes_seuils.sql
-- ============================================================
-- 048 - Alertes automatiques : seuils configurables par établissement
-- Le manager définit :
--   • Un seuil mensuel d'achats (0 = désactivé) au-delà duquel une alerte est envoyée
--   • L'activation des alertes quand le solde du jour (CA - achats) passe négatif
-- Une Edge Function (alertes-automatiques) peut appeler cette logique à intervalles.

begin;

create table if not exists public.seuils_alertes (
  id                    uuid primary key default gen_random_uuid(),
  restaurant_id         uuid not null references public.restaurants(id) on delete cascade,
  seuil_achats_mensuel  bigint not null default 0,  -- 0 = désactivé
  alerte_solde_negatif  boolean not null default false,
  modifie_le            timestamptz not null default now(),
  unique (restaurant_id)
);

alter table public.seuils_alertes enable row level security;

create policy seuils_lecture on public.seuils_alertes
  for select using (restaurant_id = public.restaurant_courant());

-- ── mes_seuils_alertes() ──────────────────────────────────────────────────────

create or replace function public.mes_seuils_alertes()
returns jsonb
language plpgsql stable security definer set search_path = public as $fn$
declare
  v_rest uuid := public.restaurant_courant();
  v_row  public.seuils_alertes%rowtype;
begin
  perform public.exiger_employe(array['manager', 'admin']);
  select * into v_row from public.seuils_alertes where restaurant_id = v_rest;
  if not found then
    return jsonb_build_object(
      'seuil_achats_mensuel', 0,
      'alerte_solde_negatif', false
    );
  end if;
  return jsonb_build_object(
    'seuil_achats_mensuel', v_row.seuil_achats_mensuel,
    'alerte_solde_negatif', v_row.alerte_solde_negatif
  );
end;
$fn$;

-- ── enregistrer_seuils_alertes() ─────────────────────────────────────────────

create or replace function public.enregistrer_seuils_alertes(
  p_seuil_achats bigint,
  p_alerte_solde boolean
) returns void
language plpgsql security definer set search_path = public as $fn$
declare
  v_rest uuid := public.restaurant_courant();
begin
  perform public.exiger_employe(array['manager', 'admin']);
  insert into public.seuils_alertes (restaurant_id, seuil_achats_mensuel, alerte_solde_negatif, modifie_le)
  values (v_rest, p_seuil_achats, p_alerte_solde, now())
  on conflict (restaurant_id) do update
    set seuil_achats_mensuel = excluded.seuil_achats_mensuel,
        alerte_solde_negatif = excluded.alerte_solde_negatif,
        modifie_le           = excluded.modifie_le;
end;
$fn$;

-- ── verifier_alertes_restaurant(p_restaurant_id uuid) ────────────────────────
-- Appelée par l'Edge Function avec service_role pour chaque établissement.
-- Renvoie la liste des alertes actives (vide = pas d'alerte à envoyer).

create or replace function public.verifier_alertes_restaurant(p_restaurant_id uuid)
returns jsonb
language plpgsql stable security definer set search_path = public as $fn$
declare
  v_debut_mois  timestamptz := date_trunc('month', now());
  v_debut_jour  timestamptz := date_trunc('day',   now());
  v_seuil       public.seuils_alertes%rowtype;
  v_achats_mois bigint;
  v_ca_jour     bigint;
  v_achats_jour bigint;
  v_alertes     jsonb := '[]'::jsonb;
begin
  select * into v_seuil from public.seuils_alertes where restaurant_id = p_restaurant_id;
  if not found then return v_alertes; end if;

  -- Achats du mois
  select coalesce(sum(montant), 0) into v_achats_mois
  from public.achats
  where restaurant_id = p_restaurant_id and achete_le >= v_debut_mois;

  -- CA et achats du jour
  select coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0) into v_ca_jour
  from public.commandes c
  join public.lignes_commande lc on lc.commande_id = c.id
  where c.restaurant_id = p_restaurant_id and c.statut <> 'annulee' and c.created_at >= v_debut_jour;

  select coalesce(sum(montant), 0) into v_achats_jour
  from public.achats
  where restaurant_id = p_restaurant_id and achete_le >= v_debut_jour;

  -- Alerte seuil achats
  if v_seuil.seuil_achats_mensuel > 0 and v_achats_mois > v_seuil.seuil_achats_mensuel then
    v_alertes := v_alertes || jsonb_build_object(
      'type',    'seuil_achats',
      'message', format('Achats du mois (%s FCFA) dépassent le seuil (%s FCFA)', v_achats_mois, v_seuil.seuil_achats_mensuel),
      'valeur',  v_achats_mois
    );
  end if;

  -- Alerte solde négatif
  if v_seuil.alerte_solde_negatif and (v_ca_jour - v_achats_jour) < 0 then
    v_alertes := v_alertes || jsonb_build_object(
      'type',    'solde_negatif',
      'message', format('Solde du jour négatif : CA %s FCFA, Achats %s FCFA', v_ca_jour, v_achats_jour),
      'valeur',  v_ca_jour - v_achats_jour
    );
  end if;

  return v_alertes;
end;
$fn$;

revoke execute on function public.mes_seuils_alertes()                    from public, anon;
revoke execute on function public.enregistrer_seuils_alertes(bigint,bool) from public, anon;
revoke execute on function public.verifier_alertes_restaurant(uuid)       from public, anon;
grant  execute on function public.mes_seuils_alertes()                    to   authenticated;
grant  execute on function public.enregistrer_seuils_alertes(bigint,bool) to   authenticated;

commit;


-- ============================================================
-- 049_rapport_periode.sql
-- ============================================================
-- 049 - rapport_periode : rapport pour toute plage de dates (hebdo ou mensuel)
-- Même logique que rapport_mensuel mais générique : pas de charges fixes (elles sont mensuelles).

begin;

create or replace function public.rapport_periode(
  p_debut         date,
  p_fin           date,         -- borne exclusive (p_debut + 7 pour une semaine)
  p_restaurant_id uuid default null
)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_rest_id  uuid;
  v_result   jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  v_rest_id := coalesce(p_restaurant_id, public.restaurant_courant());

  select jsonb_build_object(
    'debut',           p_debut::text,
    'fin',             (p_fin - interval '1 day')::text,
    'restaurant_nom',  (select nom from public.restaurants where id = v_rest_id),

    'ca', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut        <> 'annulee'
        and  c.created_at::date >= p_debut
        and  c.created_at::date <  p_fin
    ), 0)::bigint,

    'nb_commandes', coalesce((
      select count(distinct c.id)
      from   public.commandes c
      where  c.restaurant_id = v_rest_id
        and  c.statut        <> 'annulee'
        and  c.created_at::date >= p_debut
        and  c.created_at::date <  p_fin
    ), 0)::bigint,

    'achats_total', coalesce((
      select sum(a.montant)
      from   public.achats a
      where  a.restaurant_id = v_rest_id
        and  a.achete_le >= p_debut
        and  a.achete_le <  p_fin
    ), 0)::bigint,

    'achats_par_categorie', coalesce((
      select jsonb_agg(
        jsonb_build_object('nom', ca.nom, 'emoji', ca.emoji, 'montant', s.total)
        order by s.total desc
      )
      from (
        select a.categorie_id, sum(a.montant) as total
        from   public.achats a
        where  a.restaurant_id = v_rest_id
          and  a.achete_le >= p_debut
          and  a.achete_le <  p_fin
        group by a.categorie_id
      ) s
      join public.categories_achats ca on ca.id = s.categorie_id
    ), '[]'::jsonb),

    'charges_fixes',  0::bigint,
    'charges_detail', '[]'::jsonb

  ) into v_result;

  return v_result || jsonb_build_object(
    'benefice_net', (v_result->>'ca')::bigint - (v_result->>'achats_total')::bigint,
    'solde',        (v_result->>'ca')::bigint - (v_result->>'achats_total')::bigint
  );
end;
$fn$;

revoke execute on function public.rapport_periode(date, date, uuid) from public, anon;
grant  execute on function public.rapport_periode(date, date, uuid) to   authenticated;

commit;

-- ============================================================
-- 050_fix_utilisateur_courant.sql
-- ============================================================
-- 050 - Correctif : créer utilisateur_courant() manquant
-- La migration 047 appelle public.utilisateur_courant() mais cette
-- fonction n'a jamais été définie dans les migrations 001-049.
-- Alias de utilisateur_courant_id() (migration 001). Idempotent.

create or replace function public.utilisateur_courant()
returns uuid
language sql stable security definer set search_path = public
as $$
  select public.utilisateur_courant_id()
$$;

revoke execute on function public.utilisateur_courant() from public, anon;
grant  execute on function public.utilisateur_courant() to   authenticated;

-- Re-créer la policy RLS de acces_restaurants (peut manquer si 047 a échoué)
do $$ begin
  if exists (select 1 from pg_tables
             where schemaname = 'public' and tablename = 'acces_restaurants') then
    drop policy if exists acces_lecture on public.acces_restaurants;
    execute $p$
      create policy acces_lecture on public.acces_restaurants
        for select using (utilisateur_id = (select public.utilisateur_courant()))
    $p$;
  end if;
end $$;

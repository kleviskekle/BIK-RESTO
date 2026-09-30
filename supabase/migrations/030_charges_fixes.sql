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

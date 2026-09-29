-- 012 - Encaissement a la recuperation, poste Glacier, synthese par serveuse
-- Prerequis : migrations 001 a 011. Relancable. Tout ou rien (transaction).
--
--   * Nouveau poste de preparation 'glacier' (le Glacier passe par un ecran
--     de preparation comme la Cuisine, le Bar et les Brochettes).
--   * confirmer_recuperation(commande, mode) : le glissement de la serveuse
--     vaut remise du plat ET encaissement (fonds recus, mode choisi, espece par
--     defaut). La commande passe de "a encaisser" a "encaissee" (statut payee).
--   * synthese_serveuses() : encaisse / a encaisser / en cours par serveuse.

begin;

-- -----------------------------------------------------------------------------
-- 1. Poste 'glacier'
-- -----------------------------------------------------------------------------
do $fn$
declare
  r record;
begin
  -- Supprime les anciennes contraintes CHECK sur ces colonnes (noms automatiques)
  for r in
    select c.conrelid::regclass as tbl, c.conname
    from pg_constraint c
    where c.contype = 'c'
    and (
      (c.conrelid = 'public.me_activites'::regclass and pg_get_constraintdef(c.oid) like '%poste_preparation%')
      or (c.conrelid = 'public.utilisateurs'::regclass and pg_get_constraintdef(c.oid) like '%(poste %'
          and pg_get_constraintdef(c.oid) not like '%role%')
    )
  loop
    execute format('alter table %s drop constraint %I', r.tbl, r.conname);
  end loop;
end;
$fn$;

alter table public.me_activites add constraint me_activites_poste_preparation_check
  check (poste_preparation in ('cuisine', 'bar', 'glacier', 'grill', 'aucun'));

alter table public.utilisateurs add constraint utilisateurs_poste_check
  check (poste in ('cuisine', 'bar', 'glacier', 'grill'));

update public.me_activites set poste_preparation = 'glacier'
where lower(nom) like 'glac%';

-- Compte de demonstration du poste Glacier (Maquis Demo) - PIN 7777
insert into public.utilisateurs (nom, role, poste, code_pin, restaurant_id, actif)
select 'Mariam Glacier', 'cuisinier', 'glacier', '7777', r.id, true
from public.restaurants r
where r.nom = 'Maquis Demo'
and not exists (
  select 1 from public.utilisateurs u
  where u.nom = 'Mariam Glacier' and u.restaurant_id = r.id
);

-- -----------------------------------------------------------------------------
-- 2. Glissement de la serveuse = recuperation + encaissement
-- -----------------------------------------------------------------------------
drop function if exists public.confirmer_recuperation(uuid);
create or replace function public.confirmer_recuperation(
  p_commande_id uuid,
  p_mode_paiement text default 'espece'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
  v_mode text := coalesce(p_mode_paiement, 'espece');
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  if v_mode not in ('espece', 'carte', 'mobile_money') then
    raise exception 'MODE_PAIEMENT_INVALIDE';
  end if;

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;

  if v.role::text in ('serveuse', 'brochettier') and c.cree_par_id is distinct from v.id then
    raise exception 'ROLE_INTERDIT';
  end if;

  -- Deja recuperee : on renvoie l'etat (double glissement, reseau lent).
  if c.recuperee_le is not null then
    return jsonb_build_object(
      'statut', c.statut, 'recuperee_le', c.recuperee_le,
      'encaisse_le', c.encaisse_le, 'mode_paiement', c.mode_paiement
    );
  end if;

  if c.statut <> 'prete' then
    raise exception 'COMMANDE_PAS_PRETE';
  end if;

  update public.commandes
  set statut = 'payee',
      recuperee_le = now(),
      recuperee_par_id = v.id,
      -- Fonds recus a la remise, sauf si deja encaisse par le manager
      encaisse_le = coalesce(encaisse_le, now()),
      encaisse_par_id = coalesce(encaisse_par_id, v.id),
      mode_paiement = coalesce(mode_paiement, v_mode)
  where id = p_commande_id
  returning * into c;

  return jsonb_build_object(
    'statut', c.statut, 'recuperee_le', c.recuperee_le,
    'encaisse_le', c.encaisse_le, 'mode_paiement', c.mode_paiement,
    'total_cfa', round(coalesce(c.total_cfa, 0))::bigint
  );
end;
$fn$;

revoke execute on function public.confirmer_recuperation(uuid, text) from public, anon;
grant execute on function public.confirmer_recuperation(uuid, text) to authenticated;

-- -----------------------------------------------------------------------------
-- 3. Synthese du jour par serveuse (toutes categories confondues)
-- -----------------------------------------------------------------------------
create or replace function public.synthese_serveuses()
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

  select coalesce(jsonb_agg(to_jsonb(x) order by x.total_ventes desc, x.serveuse), '[]'::jsonb)
  into v_resultat
  from (
    select
      coalesce(u.nom, '?') as serveuse,
      u.role as role,
      count(*) as nb_commandes,
      round(coalesce(sum(c.total_cfa), 0))::bigint as total_ventes,
      round(coalesce(sum(c.total_cfa) filter (where c.encaisse_le is not null), 0))::bigint as encaisse,
      round(coalesce(sum(c.total_cfa) filter (
        where c.encaisse_le is not null and c.mode_paiement = 'espece'), 0))::bigint as especes,
      round(coalesce(sum(c.total_cfa) filter (where c.encaisse_le is null), 0))::bigint as a_encaisser,
      count(*) filter (where c.encaisse_le is null) as nb_a_encaisser,
      count(*) filter (where c.statut in ('en_attente', 'en_cuisine')) as nb_en_preparation,
      count(*) filter (where c.statut = 'prete') as nb_pretes
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    where c.restaurant_id = v.restaurant_id
    and c.statut <> 'annulee'
    and (c.created_at >= date_trunc('day', now()) or c.encaisse_le is null)
    group by u.id, u.nom, u.role
  ) x;

  return v_resultat;
end;
$fn$;

revoke execute on function public.synthese_serveuses() from public, anon;
grant execute on function public.synthese_serveuses() to authenticated;

commit;

-- Recapitulatif des postes
select a.nom as activite, a.poste_preparation as poste, a.visible_service as vendue_par_serveuses
from public.me_activites a
join public.restaurants r on r.id = a.restaurant_id
where r.nom = 'Maquis Demo'
order by a.nom;

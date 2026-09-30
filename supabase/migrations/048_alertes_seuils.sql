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

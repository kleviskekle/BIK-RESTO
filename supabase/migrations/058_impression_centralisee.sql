-- 058 - Impression centralisée sur le poste Manager
-- Prérequis : migrations 001 à 057. Relancable. Tout ou rien (transaction).
--
--   * commandes.imprime_le : horodatage de la première impression du ticket.
--     NULL = ticket pas encore imprimé. Évite les doublons même en cas de
--     reconnexion ou de démarrage sur plusieurs postes Manager simultanément.
--   * marquer_commande_imprimee() : RPC idempotente — met à jour imprime_le
--     uniquement si NULL ; retourne la valeur effective.
--   * commandes_manager() : inclut imprime_le dans le JSON renvoyé afin que
--     le Flutter puisse filtrer les commandes déjà imprimées côté serveur
--     (en complément du suivi local SharedPreferences).

begin;

-- ── 1. Colonne imprime_le ─────────────────────────────────────────────────────

alter table public.commandes
  add column if not exists imprime_le timestamptz default null;

comment on column public.commandes.imprime_le is
  'Horodatage de la première impression du ticket sur le poste Manager. '
  'NULL = pas encore imprimé.';

-- Index partiel : accès rapide aux commandes non encore imprimées.
create index if not exists commandes_imprime_le_null_idx
  on public.commandes (created_at desc)
  where imprime_le is null;

-- ── 2. RPC marquer_commande_imprimee ─────────────────────────────────────────
-- Idempotente : écrit uniquement si imprime_le est NULL (première impression).
-- Retourne l'horodatage effectif (pour confirmation côté Flutter).
-- Réservée au manager et à l'admin (même établissement que la commande).

create or replace function public.marquer_commande_imprimee(p_commande_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_now     timestamptz := now();
  v_resultat timestamptz;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  -- Mise à jour atomique : CAS uniquement si NULL
  update public.commandes
  set imprime_le = v_now
  where id = p_commande_id
    and restaurant_id = v.restaurant_id
    and imprime_le is null;

  -- Renvoie la valeur finale (mise à jour ou déjà existante)
  select imprime_le
  into v_resultat
  from public.commandes
  where id = p_commande_id
    and restaurant_id = v.restaurant_id;

  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;

  return v_resultat;
end;
$fn$;

revoke execute on function public.marquer_commande_imprimee(uuid) from public, anon;
grant  execute on function public.marquer_commande_imprimee(uuid) to authenticated;

-- ── 3. commandes_manager : + imprime_le ──────────────────────────────────────
-- Reprend la version de la migration 024 en ajoutant le champ imprime_le
-- dans le JSON retourné (pour que le Flutter puisse vérifier l'état côté serveur).

create or replace function public.commandes_manager()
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

  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc), '[]'::jsonb)
  into v_resultat
  from (
    select
      c.id,
      c.numero,
      c.type_commande,
      c.num_table,
      c.statut,
      c.created_at,
      round(coalesce(c.total_cfa, 0))::bigint as total_cfa,
      c.mode_paiement,
      c.encaisse_le,
      c.motif_annulation,
      c.session_caisse_id,
      c.prete_le,
      c.recuperee_le,
      c.imprime_le,                   -- ← nouveau champ
      u.nom  as serveuse,
      u.role as emetteur_role,
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id',            lc.id,
                 'produit_id',    p.id,
                 'produit',       p.nom,
                 'quantite',      lc.quantite,
                 'prix_unitaire', round(lc.prix_unitaire_cfa)::bigint,
                 'statut',        lc.statut_cuisine,
                 'activite',      a.nom,
                 'poste',         a.poste_preparation
               ) order by a.nom, p.nom)
        from public.lignes_commande lc
        join public.produits       p  on p.id  = lc.produit_id
        join public.me_activites   a  on a.id  = p.activite_id
        where lc.commande_id = c.id
      ), '[]'::jsonb) as lignes
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    where c.restaurant_id = v.restaurant_id
      and (
        c.created_at >= date_trunc('day', now())
        or (c.encaisse_le is null and c.statut <> 'annulee')
      )
  ) x;

  return v_resultat;
end;
$fn$;

-- Pas de GRANT supplémentaire : la signature est identique à la migration 024.

commit;

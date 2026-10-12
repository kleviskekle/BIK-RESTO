-- ─────────────────────────────────────────────────────────────────────────────
-- Migration 064 — Archivage et nettoyage de l'historique (admin uniquement)
--
-- Deux fonctions :
--   admin_archiver_commandes(p_restaurant_id, p_jours)  → export JSON
--   admin_supprimer_historique(p_restaurant_id)         → suppression totale
-- ─────────────────────────────────────────────────────────────────────────────

begin;

-- ── Export JSON : toutes les commandes + lignes des N derniers jours ──────────

create or replace function public.admin_archiver_commandes(
  p_restaurant_id uuid default null,
  p_jours         int  default 2
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v          public.utilisateurs%rowtype;
  v_rest_id  uuid;
  v_commandes jsonb;
begin
  v := public.exiger_employe(array['admin']);
  v_rest_id := coalesce(p_restaurant_id, v.restaurant_id);

  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc), '[]'::jsonb)
  into v_commandes
  from (
    select
      c.id,
      c.numero,
      c.type_commande,
      c.num_table,
      c.statut,
      c.created_at,
      round(coalesce(c.total_cfa, 0))::bigint                       as total_cfa,
      c.mode_paiement,
      c.encaisse_le,
      c.motif_annulation,
      coalesce(u.prenom || ' ' || u.nom, 'Inconnu')                 as serveuse,
      coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'produit_id',    lc.produit_id,
            'produit',       p.nom,
            'quantite',      lc.quantite,
            'prix_unitaire', round(lc.prix_unitaire_cfa)::bigint
          ) order by p.nom
        )
        from public.lignes_commande lc
        join public.produits p on p.id = lc.produit_id
        where lc.commande_id = c.id
      ), '[]'::jsonb)                                               as lignes
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    where c.restaurant_id = v_rest_id
      and c.created_at >= now() - (p_jours::text || ' days')::interval
  ) x;

  return jsonb_build_object(
    'restaurant_id', v_rest_id,
    'exporte_le',    to_char(now(), 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'jours',         p_jours,
    'nb_commandes',  coalesce(jsonb_array_length(v_commandes), 0),
    'commandes',     v_commandes
  );
end;
$fn$;

-- ── Suppression complète de toutes les commandes d'un restaurant ──────────────
-- ATTENTION : irréversible. La sauvegarde via admin_archiver_commandes doit être
-- effectuée et vérifiée avant d'appeler cette fonction.

create or replace function public.admin_supprimer_historique(p_restaurant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v              public.utilisateurs%rowtype;
  v_nb_commandes int;
  v_nb_lignes    int;
begin
  v := public.exiger_employe(array['admin']);

  -- p_restaurant_id obligatoire : pas de suppression accidentelle multi-restaurant
  if p_restaurant_id is null then
    raise exception 'ETABLISSEMENT_INVALIDE';
  end if;

  -- Compter avant suppression (pour le rapport de retour)
  select count(*) into v_nb_commandes
    from public.commandes
    where restaurant_id = p_restaurant_id;

  select count(*) into v_nb_lignes
    from public.lignes_commande lc
    join public.commandes c on c.id = lc.commande_id
    where c.restaurant_id = p_restaurant_id;

  -- Supprimer dans l'ordre des dépendances (remises → lignes → commandes)
  delete from public.remises_caisse rc
    using public.commandes c
    where rc.commande_id = c.id
      and c.restaurant_id = p_restaurant_id;

  delete from public.lignes_commande lc
    using public.commandes c
    where lc.commande_id = c.id
      and c.restaurant_id = p_restaurant_id;

  delete from public.commandes
    where restaurant_id = p_restaurant_id;

  return jsonb_build_object(
    'nb_commandes_supprimees', v_nb_commandes,
    'nb_lignes_supprimees',    v_nb_lignes,
    'supprime_le',             to_char(now(), 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$fn$;

-- ── Droits ────────────────────────────────────────────────────────────────────

revoke execute on function public.admin_archiver_commandes(uuid, int) from public, anon;
revoke execute on function public.admin_supprimer_historique(uuid)     from public, anon;

grant execute on function public.admin_archiver_commandes(uuid, int) to authenticated;
grant execute on function public.admin_supprimer_historique(uuid)     to authenticated;

commit;

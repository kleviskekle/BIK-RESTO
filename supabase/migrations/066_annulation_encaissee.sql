-- ─────────────────────────────────────────────────────────────────────────────
-- Migration 066 — Annulation de commandes encaissées (Manager + Admin)
--
-- Modifie annuler_commande :
--   * Autorise les rôles manager ET admin (avant : admin uniquement).
--   * Supprime le guard COMMANDE_ENCAISSEE : une commande payée peut
--     désormais être annulée avec motif obligatoire.
--   * Comportement inchangé : remise en stock, traçabilité complète
--     (annulee_par_id, annulee_le, motif_annulation).
-- ─────────────────────────────────────────────────────────────────────────────

begin;

create or replace function public.annuler_commande(p_commande_id uuid, p_motif text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if p_motif is null or length(trim(p_motif)) < 3 then
    raise exception 'MOTIF_OBLIGATOIRE';
  end if;

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if c.statut = 'annulee' then
    raise exception 'COMMANDE_DEJA_ANNULEE';
  end if;

  -- Remise en stock des articles suivis
  update public.produits p
  set stock_actuel = coalesce(p.stock_actuel, 0) + l.q
  from (
    select lc.produit_id, sum(lc.quantite) as q
    from public.lignes_commande lc
    where lc.commande_id = p_commande_id
    group by lc.produit_id
  ) l
  where p.id = l.produit_id
    and coalesce(p.suivi_stock, false);

  update public.commandes
  set statut             = 'annulee',
      motif_annulation   = trim(p_motif),
      annulee_par_id     = v.id,
      annulee_le         = now()
  where id = p_commande_id;

  return jsonb_build_object('statut', 'annulee');
end;
$fn$;

commit;

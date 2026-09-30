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

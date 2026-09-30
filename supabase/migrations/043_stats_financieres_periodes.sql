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

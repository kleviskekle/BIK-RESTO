-- 008 - Correctif du bilan d'un poste : un article archive dans la journee
--       reste liste s'il a ete vendu, pour que la somme des lignes egale le total.
-- Prerequis : migration 006. Relancable.

begin;

create or replace function public.bilan_poste(p_poste text default 'grill')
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
  act as (
    select a.* from public.me_activites a
    where a.restaurant_id = v.restaurant_id and a.poste_preparation = p_poste
  ),
  ventes as (
    select p.id as produit_id, lc.quantite, lc.quantite * lc.prix_unitaire_cfa as montant,
           c.encaisse_le is not null as encaissee
    from public.lignes_commande lc
    join public.commandes c on c.id = lc.commande_id
    join public.produits p on p.id = lc.produit_id
    where c.restaurant_id = v.restaurant_id
    and c.created_at >= v_debut
    and c.statut <> 'annulee'
    and p.activite_id in (select id from act)
  )
  select jsonb_build_object(
    'poste', p_poste,
    'activites', coalesce((select jsonb_agg(nom order by nom) from act), '[]'::jsonb),
    'ca_vendu', round(coalesce((select sum(montant) from ventes), 0))::bigint,
    'ca_encaisse', round(coalesce((select sum(montant) from ventes where encaissee), 0))::bigint,
    'nb_articles', coalesce((select sum(quantite) from ventes), 0),
    'articles', coalesce((
      select jsonb_agg(jsonb_build_object(
               'produit', p.nom,
               'quantite', coalesce(t.q, 0),
               'montant', round(coalesce(t.m, 0))::bigint,
               'suivi_stock', coalesce(p.suivi_stock, false) and not p.archive,
               'stock', coalesce(p.stock_actuel, 0),
               'en_vente', coalesce(p.en_vente, true) and not p.archive
             ) order by coalesce(t.q, 0) desc, p.nom)
      from public.produits p
      left join (
        select produit_id, sum(quantite) as q, sum(montant) as m
        from ventes group by produit_id
      ) t on t.produit_id = p.id
      where p.activite_id in (select id from act)
      and (not p.archive or t.q is not null)
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

commit;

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

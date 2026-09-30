-- 042 : Analyse des bénéfices par produit et par catégorie
-- Nouvelle fonction analyse_benefices(debut, fin)
-- Prerequis : migration 041 (prix_achat sur produits).

begin;

-- Calcul sur les commandes validées (non annulées) :
--   CA = prix_unitaire_cfa réel de la ligne (immunisé contre les changements de tarif)
--   Coût = prix_achat actuel du produit * quantité
--   Bénéfice = CA - Coût
create or replace function public.analyse_benefices(
  p_debut timestamptz,
  p_fin   timestamptz
)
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

  if p_debut is null or p_fin is null or p_fin <= p_debut or p_fin - p_debut > interval '400 days' then
    raise exception 'PERIODE_INVALIDE';
  end if;

  with ventes as (
    select
      lc.produit_id,
      p.nom             as produit,
      a.nom             as categorie,
      a.poste_preparation as poste,
      sum(lc.quantite)::int                                      as quantite,
      round(sum(lc.quantite * lc.prix_unitaire_cfa))::bigint     as ca,
      round(sum(lc.quantite * coalesce(p.prix_achat, 0)))::bigint as cout,
      round(sum(lc.quantite * (lc.prix_unitaire_cfa - coalesce(p.prix_achat, 0))))::bigint as benefice
    from public.commandes c
    join public.lignes_commande lc on lc.commande_id = c.id
    join public.produits         p  on p.id           = lc.produit_id
    join public.me_activites     a  on a.id           = p.activite_id
    where c.restaurant_id = v.restaurant_id
    and   c.created_at   >= p_debut
    and   c.created_at   <  p_fin
    and   c.statut       <> 'annulee'
    group by lc.produit_id, p.nom, a.nom, a.poste_preparation
  )
  select jsonb_build_object(

    -- KPIs globaux
    'resume', jsonb_build_object(
      'ca_total',       coalesce(sum(ca),       0),
      'cout_total',     coalesce(sum(cout),      0),
      'benefice_total', coalesce(sum(benefice),  0),
      'marge_moyenne',  case when coalesce(sum(ca), 0) = 0 then 0
                             else round(coalesce(sum(benefice), 0) * 100.0 / sum(ca))
                        end
    ),

    -- Détail par produit (trié bénéfice décroissant)
    'par_produit', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'produit',    v2.produit,
          'categorie',  v2.categorie,
          'poste',      v2.poste,
          'quantite',   v2.quantite,
          'ca',         v2.ca,
          'cout',       v2.cout,
          'benefice',   v2.benefice,
          'marge_pct',  case when v2.ca = 0 then 0
                             else round(v2.benefice * 100.0 / v2.ca) end
        )
        order by v2.benefice desc, v2.ca desc
      )
      from ventes v2
    ), '[]'::jsonb),

    -- Synthèse par catégorie
    'par_categorie', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'categorie',  cat,
          'poste',      poste,
          'quantite',   sum_q,
          'ca',         sum_ca,
          'cout',       sum_cout,
          'benefice',   sum_b,
          'marge_pct',  case when sum_ca = 0 then 0
                             else round(sum_b * 100.0 / sum_ca) end,
          'nb_produits', nb_p
        )
        order by sum_b desc
      )
      from (
        select
          categorie as cat,
          poste,
          sum(quantite)::int    as sum_q,
          sum(ca)::bigint       as sum_ca,
          sum(cout)::bigint     as sum_cout,
          sum(benefice)::bigint as sum_b,
          count(*)::int         as nb_p
        from ventes
        group by categorie, poste
      ) cats
    ), '[]'::jsonb)

  )
  into v_resultat
  from ventes;

  return v_resultat;
end;
$fn$;

revoke execute on function public.analyse_benefices(timestamptz, timestamptz) from public, anon;
grant  execute on function public.analyse_benefices(timestamptz, timestamptz) to authenticated;

commit;

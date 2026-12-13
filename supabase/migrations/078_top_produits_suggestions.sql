-- Migration 078 : top_produits_suggestions — classement des articles
-- à fort taux de conversion, commission ou volume de ventes via suggestions.
-- Accessible à tous les rôles (serveuse, brochettier, manager, admin).

drop function if exists public.top_produits_suggestions(text);

create function public.top_produits_suggestions(p_critere text default 'conversion')
returns table (
  produit_id               uuid,
  nom                      text,
  activite_nom             text,
  prix                     bigint,
  image_url                text,
  nb_affiches              int,
  nb_acceptes              int,
  taux_conversion_percent  int,
  commission_total_cfa     bigint,
  commission_moy_cfa       int,
  accroche                 text
)
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  return query
  with
  affiches as (
    select se.produit_id, count(*)::int as nb
    from   public.suggestion_evenements se
    where  se.type          = 'affiche'
      and  se.restaurant_id = v.restaurant_id
      and  se.created_at   >= now() - interval '30 days'
    group by se.produit_id
  ),
  acceptes as (
    select sa.produit_id,
           count(*)::int                       as nb,
           sum(sa.commission_montant_cfa)::bigint as comm_total
    from   public.suggestion_attributions sa
    where  sa.restaurant_id = v.restaurant_id
      and  sa.created_at   >= now() - interval '30 days'
    group by sa.produit_id
  ),
  accroche_cte as (
    select distinct on (sr.produit_suggere_id)
           sr.produit_suggere_id,
           sr.libelle
    from   public.suggestion_regles sr
    where  sr.restaurant_id = v.restaurant_id
      and  sr.actif         = true
      and  sr.libelle      <> ''
    order  by sr.produit_suggere_id, sr.priorite desc
  )
  select
    p.id,
    p.nom,
    act.nom                                     as activite_nom,
    round(p.prix)::bigint,
    p.image_url::text,
    coalesce(aff.nb, 0),
    coalesce(acc.nb, 0),
    case when coalesce(aff.nb, 0) > 0
         then (coalesce(acc.nb, 0) * 100 / aff.nb)::int
         else 0
    end                                         as taux_conversion_percent,
    coalesce(acc.comm_total, 0),
    case when coalesce(acc.nb, 0) > 0
         then (coalesce(acc.comm_total, 0) / acc.nb)::int
         else 0
    end                                         as commission_moy_cfa,
    coalesce(acr.libelle, '')
  from   public.produits          p
  join   public.me_activites      act on act.id = p.activite_id
  left   join affiches            aff on aff.produit_id = p.id
  left   join acceptes            acc on acc.produit_id = p.id
  left   join accroche_cte        acr on acr.produit_suggere_id = p.id
  where  act.restaurant_id = v.restaurant_id
    and  coalesce(p.en_vente, true)
    and  (coalesce(aff.nb, 0) > 0 or coalesce(acc.nb, 0) > 0)
  order  by
    case p_critere
      when 'commission' then coalesce(acc.comm_total, 0)
      when 'ventes'     then coalesce(acc.nb, 0)
      else
        case when coalesce(aff.nb, 0) > 0
             then coalesce(acc.nb, 0) * 100 / aff.nb
             else 0
        end
    end desc nulls last,
    coalesce(acc.nb, 0) desc nulls last
  limit 30;
end;
$fn$;

revoke execute on function public.top_produits_suggestions(text) from public, anon;
grant  execute on function public.top_produits_suggestions(text) to authenticated;

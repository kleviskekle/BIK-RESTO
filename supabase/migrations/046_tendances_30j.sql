-- 046 - Tendances sur 30 jours glissants : CA, achats, bénéfice net par jour
-- Alimente les courbes de tendance du tableau de bord manager.

begin;

create or replace function public.tendances_30j()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_rest_id uuid;
  v_debut   date := current_date - 29;
begin
  perform public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.restaurant_courant();

  return coalesce(
    (
      select jsonb_agg(
        jsonb_build_object(
          'jour',      to_char(g.jour, 'YYYY-MM-DD'),
          'ca',        coalesce(ca.total,  0),
          'achats',    coalesce(ach.total, 0),
          'benefice',  coalesce(ben.total, 0)
        ) order by g.jour
      )
      from generate_series(v_debut, current_date, '1 day'::interval) g(jour)

      left join lateral (
        select sum(lc.prix_unitaire_cfa * lc.quantite) as total
        from   public.commandes c
        join   public.lignes_commande lc on lc.commande_id = c.id
        where  c.restaurant_id = v_rest_id
          and  c.statut <> 'annulee'
          and  c.created_at::date = g.jour::date
      ) ca on true

      left join lateral (
        select sum(a.montant) as total
        from   public.achats a
        where  a.restaurant_id = v_rest_id
          and  a.achete_le = g.jour::date
      ) ach on true

      left join lateral (
        select sum((lc.prix_unitaire_cfa - p.prix_achat) * lc.quantite) as total
        from   public.commandes c
        join   public.lignes_commande lc on lc.commande_id = c.id
        join   public.produits p          on p.id = lc.produit_id
        where  c.restaurant_id = v_rest_id
          and  c.statut <> 'annulee'
          and  c.created_at::date = g.jour::date
      ) ben on true
    ),
    '[]'::jsonb
  );
end;
$fn$;

revoke execute on function public.tendances_30j() from public, anon;
grant  execute on function public.tendances_30j() to   authenticated;

commit;

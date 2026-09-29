-- 016 - Ecran de preparation : role de l'emetteur de la commande
--       (accuse de reception : "Serveuse" ou "Manager" affiche en plein ecran).
-- Prerequis : migrations 001 a 015. Relancable. Tout ou rien (transaction).
-- Version 006 de commandes_cuisine + champ emetteur_role.

begin;

create or replace function public.commandes_cuisine()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_poste text;
  v_commandes jsonb;
begin
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
  v_poste := public.poste_employe(v);

  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at), '[]'::jsonb)
  into v_commandes
  from (
    select
      c.id, c.numero, c.type_commande, c.num_table, c.statut, c.created_at,
      u.nom as serveuse,
      u.role as emetteur_role,
      l.lignes
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    cross join lateral (
      select jsonb_agg(jsonb_build_object(
               'id', lc.id,
               'produit', p.nom,
               'activite_id', a.id,
               'activite', a.nom,
               'poste', a.poste_preparation,
               'quantite', lc.quantite,
               'statut', lc.statut_cuisine
             ) order by a.nom, p.nom) as lignes
      from public.lignes_commande lc
      join public.produits p on p.id = lc.produit_id
      join public.me_activites a on a.id = p.activite_id
      where lc.commande_id = c.id
      and a.poste_preparation <> 'aucun'
      and (v_poste is null or a.poste_preparation = v_poste)
    ) l
    where c.restaurant_id = v.restaurant_id
    and c.statut in ('en_attente', 'en_cuisine', 'prete')
    and c.created_at > now() - interval '24 hours'
    and l.lignes is not null
  ) x;

  return jsonb_build_object('poste', v_poste, 'commandes', v_commandes);
end;
$fn$;

commit;

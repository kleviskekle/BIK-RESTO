-- 086 : l'ecran cuisine garde une commande non terminee jusqu'a ce qu'elle
-- soit terminee (plus de limite de 24 h apres l'envoi).
--
-- Avant : commandes_cuisine() ne renvoyait que les commandes en_attente /
-- en_cuisine / prete creees dans les 24 dernieres heures (version 020).
-- Une commande non terminee disparaissait de l'ecran 24 h apres son envoi.
-- Maintenant : seule la ligne "c.created_at > now() - interval '24 hours'"
-- est retiree. Tout le reste est identique a la version 020 (droits,
-- security definer, search_path inchanges par create or replace).
-- Une commande oubliee se retire de l'ecran en l'annulant (manager).

begin;

do $chk$
declare
  v_md5 text;
begin
  select md5(replace(p.prosrc, E'\r', '')) into v_md5
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'commandes_cuisine';
  if v_md5 is distinct from '3a504fc9d482147ad74a128ce9989f3f' then
    raise exception 'commandes_cuisine a change depuis la version 020 (md5 %), migration 086 a revoir', v_md5;
  end if;
end;
$chk$;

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
      round(coalesce(c.total_cfa, 0))::bigint as total_cfa,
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
               'prix', round(coalesce(lc.prix_unitaire_cfa, 0))::bigint,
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
    and l.lignes is not null
  ) x;

  return jsonb_build_object('poste', v_poste, 'commandes', v_commandes);
end;
$fn$;

commit;

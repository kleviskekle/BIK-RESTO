-- 020 - Ecran de preparation : manager / admin en lecture seule, prix visibles
-- Prerequis : migrations 001 a 019. Relancable. Tout ou rien (transaction).
--
--   * maj_statut_cuisine : reserve aux postes de preparation (cuisinier,
--     brochettier). Le manager et l'admin ne peuvent plus changer le statut
--     d'une commande depuis l'ecran de preparation (ROLE_INTERDIT).
--   * commandes_cuisine : prix unitaire de chaque ligne ('prix') et total de
--     la commande ('total_cfa'), affiches au manager (supervision).
-- Versions 016 (commandes_cuisine) et 006 (maj_statut_cuisine) + ces changements.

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
    and c.created_at > now() - interval '24 hours'
    and l.lignes is not null
  ) x;

  return jsonb_build_object('poste', v_poste, 'commandes', v_commandes);
end;
$fn$;

create or replace function public.maj_statut_cuisine(
  p_commande_id uuid,
  p_statut text,
  p_lignes uuid[] default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_poste text;
  v_commande public.commandes%rowtype;
  v_tout_pret boolean;
  v_entame boolean;
  v_nouveau text;
begin
  -- Seuls les postes de preparation agissent (manager / admin : lecture seule)
  v := public.exiger_employe(array['cuisinier', 'brochettier']);
  v_poste := public.poste_employe(v);

  select * into v_commande
  from public.commandes
  where id = p_commande_id
  and restaurant_id = v.restaurant_id
  for update;

  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;

  if v_poste is not null and not exists (
    select 1
    from public.lignes_commande lc
    join public.produits p on p.id = lc.produit_id
    join public.me_activites a on a.id = p.activite_id
    where lc.commande_id = p_commande_id
    and a.poste_preparation = v_poste
  ) then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;

  if v_commande.statut not in ('en_attente', 'en_cuisine', 'prete') then
    raise exception 'COMMANDE_CLOTUREE';
  end if;

  if p_statut = 'servie' then
    if v_commande.statut <> 'prete' then
      raise exception 'COMMANDE_PAS_PRETE';
    end if;
    v_nouveau := case when v_commande.encaisse_le is not null then 'payee' else 'servie' end;
    update public.commandes set statut = v_nouveau where id = p_commande_id;
    return jsonb_build_object('statut', v_nouveau);
  end if;

  if p_statut is null or p_statut not in ('en_attente', 'en_preparation', 'prete') then
    raise exception 'STATUT_INVALIDE';
  end if;

  update public.lignes_commande lc
  set statut_cuisine = p_statut
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where lc.commande_id = p_commande_id
  and p.id = lc.produit_id
  and a.poste_preparation <> 'aucun'
  and (v_poste is null or a.poste_preparation = v_poste)
  and (p_lignes is null or lc.id = any (p_lignes));

  select bool_and(statut_cuisine = 'prete'), bool_or(statut_cuisine <> 'en_attente')
  into v_tout_pret, v_entame
  from public.lignes_commande
  where commande_id = p_commande_id;

  v_nouveau := case
    when v_tout_pret then 'prete'
    when v_entame then 'en_cuisine'
    else 'en_attente'
  end;

  update public.commandes set statut = v_nouveau where id = p_commande_id;

  return jsonb_build_object('statut', v_nouveau);
end;
$fn$;

commit;

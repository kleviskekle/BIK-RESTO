-- 006 - Role Brochettier + gestion du catalogue par le manager
-- Prerequis : migrations 001 a 005.
-- Script relancable (idempotent). Tout ou rien (transaction).
--
--   Brochettier : ne recoit que les articles des activites dont le poste est
--                 'grill' (Brochettes).
--   Manager / admin : creation, modification, suppression des articles de
--                 toutes les categories.
--   Suppression : un article deja vendu est ARCHIVE (et non supprime), car la
--                 cle etrangere lignes_commande -> produits est en ON DELETE
--                 CASCADE : supprimer effacerait des lignes de commandes passees.

begin;

-- -----------------------------------------------------------------------------
-- 1. Nouveau role 'brochettier'
-- -----------------------------------------------------------------------------
alter table public.utilisateurs drop constraint if exists utilisateurs_role_check;
alter table public.utilisateurs add constraint utilisateurs_role_check
  check ((role)::text = any (array['admin', 'manager', 'serveuse', 'cuisinier', 'brochettier']));

-- Compte de demonstration du grill -> brochettier (PIN inchange : 6666)
update public.utilisateurs
set role = 'brochettier', nom = 'Seydou Brochettier'
where nom in ('Seydou Grill', 'Seydou Brochettier')
and restaurant_id in (select id from public.restaurants where nom = 'Maquis Demo');

-- Poste de preparation d'un employe (null = tous les postes : manager / admin)
create or replace function public.poste_employe(v public.utilisateurs)
returns text
language sql
immutable
as $fn$
  select case v.role::text
    when 'cuisinier' then coalesce(v.poste, 'cuisine')
    when 'brochettier' then 'grill'
  end;
$fn$;

revoke execute on function public.poste_employe(public.utilisateurs) from public, anon, authenticated;

-- Lecture des commandes (temps reel) : ajout du brochettier
drop policy if exists commandes_lecture_equipe on public.commandes;
create policy commandes_lecture_equipe
on public.commandes
for select
to authenticated
using (
  restaurant_id = (select public.restaurant_courant())
  and (
    (select public.role_courant()) in ('cuisinier', 'brochettier', 'manager', 'admin')
    or cree_par_id = (select public.utilisateur_courant_id())
  )
);

-- -----------------------------------------------------------------------------
-- 2. Articles archives
-- -----------------------------------------------------------------------------
alter table public.produits add column if not exists archive boolean not null default false;

create or replace function public.lister_produits_vente()
returns table (
  id uuid,
  nom text,
  prix_vente_cfa bigint,
  activite_id uuid,
  activite_nom text,
  stock_actuel int,
  suivi_stock boolean
)
language plpgsql
stable
security definer
set search_path = public
as $fn$
#variable_conflict use_column
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin']);

  return query
  select p.id, p.nom::text, round(p.prix_vente_cfa)::bigint, a.id, a.nom::text,
         coalesce(p.stock_actuel, 0), coalesce(p.suivi_stock, false)
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where a.restaurant_id = v.restaurant_id
  and coalesce(p.en_vente, true)
  and not p.archive
  and (v.role::text <> 'serveuse' or a.visible_service)
  order by a.nom, p.nom;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 3. Ecran de preparation : cuisinier (son poste), brochettier (grill),
--    manager / admin (tous les postes)
-- -----------------------------------------------------------------------------
create or replace function public.lister_activites()
returns table (id uuid, nom text)
language plpgsql
stable
security definer
set search_path = public
as $fn$
#variable_conflict use_column
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'cuisinier', 'brochettier', 'manager', 'admin']);
  return query
  select a.id, a.nom::text
  from public.me_activites a
  where a.restaurant_id = v.restaurant_id
  order by a.nom;
end;
$fn$;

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
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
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

-- -----------------------------------------------------------------------------
-- 4. Catalogue (manager / admin) : activites + articles non archives
-- -----------------------------------------------------------------------------
create or replace function public.catalogue_manager()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', a.id,
           'nom', a.nom,
           'poste', a.poste_preparation,
           'visible_service', a.visible_service,
           'articles', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'id', p.id,
                      'nom', p.nom,
                      'prix', round(p.prix_vente_cfa)::bigint,
                      'en_vente', coalesce(p.en_vente, true),
                      'suivi_stock', coalesce(p.suivi_stock, false),
                      'stock', coalesce(p.stock_actuel, 0)
                    ) order by p.nom)
             from public.produits p
             where p.activite_id = a.id
             and not p.archive
           ), '[]'::jsonb)
         ) order by a.nom), '[]'::jsonb)
  into v_resultat
  from public.me_activites a
  where a.restaurant_id = v.restaurant_id;

  return v_resultat;
end;
$fn$;

-- Creation (p_id null) ou modification d'un article
create or replace function public.enregistrer_produit(
  p_id uuid,
  p_activite_id uuid,
  p_nom text,
  p_prix numeric,
  p_en_vente boolean,
  p_suivi_stock boolean,
  p_stock int
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_nom text := trim(coalesce(p_nom, ''));
  v_id uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if length(v_nom) < 2 or length(v_nom) > 100 then
    raise exception 'NOM_INVALIDE';
  end if;
  if p_prix is null or p_prix <= 0 or p_prix > 10000000 or p_prix <> round(p_prix) then
    raise exception 'PRIX_INVALIDE';
  end if;
  if p_stock is not null and p_stock < 0 then
    raise exception 'STOCK_INVALIDE';
  end if;
  if not exists (
    select 1 from public.me_activites a
    where a.id = p_activite_id and a.restaurant_id = v.restaurant_id
  ) then
    raise exception 'ACTIVITE_INVALIDE';
  end if;

  -- Pas deux articles du meme nom dans une activite
  if exists (
    select 1 from public.produits p
    where p.activite_id = p_activite_id
    and lower(p.nom) = lower(v_nom)
    and not p.archive
    and p.id is distinct from p_id
  ) then
    raise exception 'PRODUIT_EXISTE';
  end if;

  if p_id is null then
    insert into public.produits (activite_id, nom, prix_vente_cfa, en_vente, suivi_stock, stock_actuel)
    values (p_activite_id, v_nom, p_prix, coalesce(p_en_vente, true),
            coalesce(p_suivi_stock, false), coalesce(p_stock, 0))
    returning id into v_id;
  else
    update public.produits p
    set activite_id = p_activite_id,
        nom = v_nom,
        prix_vente_cfa = p_prix,
        en_vente = coalesce(p_en_vente, true),
        suivi_stock = coalesce(p_suivi_stock, false),
        stock_actuel = coalesce(p_stock, p.stock_actuel)
    where p.id = p_id
    and not p.archive
    and p.activite_id in (select a.id from public.me_activites a where a.restaurant_id = v.restaurant_id)
    returning p.id into v_id;

    if v_id is null then
      raise exception 'PRODUIT_INTROUVABLE';
    end if;
  end if;

  return jsonb_build_object('id', v_id);
end;
$fn$;

-- Suppression : definitive si jamais vendu, sinon archivage
create or replace function public.supprimer_produit(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if not exists (
    select 1 from public.produits p
    join public.me_activites a on a.id = p.activite_id
    where p.id = p_id and a.restaurant_id = v.restaurant_id and not p.archive
  ) then
    raise exception 'PRODUIT_INTROUVABLE';
  end if;

  if exists (select 1 from public.lignes_commande lc where lc.produit_id = p_id) then
    update public.produits set archive = true, en_vente = false where id = p_id;
    return jsonb_build_object('resultat', 'archive');
  end if;

  delete from public.produits where id = p_id;
  return jsonb_build_object('resultat', 'supprime');
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 5. Personnel de l'etablissement (sans le PIN) + presence en service
-- -----------------------------------------------------------------------------
create or replace function public.personnel_manager()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', u.id,
           'nom', u.nom,
           'role', u.role,
           'poste', public.poste_employe(u),
           'actif', coalesce(u.actif, true),
           'en_service_depuis', (
             select max(s.ouverte_le) from public.sessions_employes s
             where s.utilisateur_id = u.id
             and s.ouverte_le > now() - public.duree_session_employe()
           ),
           'caisse_ouverte', exists (
             select 1 from public.sessions_caisse sc
             where sc.serveuse_id = u.id and sc.statut = 'ouverte'
           )
         ) order by u.role, u.nom), '[]'::jsonb)
  into v_resultat
  from public.utilisateurs u
  where u.restaurant_id = v.restaurant_id;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 6. Bilan du jour d'un poste de preparation (defaut : grill = Brochettes)
--    CA vendu (hors annulations) et encaisse, volume et montant par article,
--    stocks des articles du poste.
-- -----------------------------------------------------------------------------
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
               'suivi_stock', coalesce(p.suivi_stock, false),
               'stock', coalesce(p.stock_actuel, 0),
               'en_vente', coalesce(p.en_vente, true)
             ) order by coalesce(t.q, 0) desc, p.nom)
      from public.produits p
      left join (
        select produit_id, sum(quantite) as q, sum(montant) as m
        from ventes group by produit_id
      ) t on t.produit_id = p.id
      where p.activite_id in (select id from act)
      and not p.archive
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 7. Droits
-- -----------------------------------------------------------------------------
revoke execute on function public.personnel_manager() from public, anon;
revoke execute on function public.bilan_poste(text) from public, anon;
grant execute on function public.personnel_manager() to authenticated;
grant execute on function public.bilan_poste(text) to authenticated;

revoke execute on function public.catalogue_manager() from public, anon;
revoke execute on function public.enregistrer_produit(uuid, uuid, text, numeric, boolean, boolean, int) from public, anon;
revoke execute on function public.supprimer_produit(uuid) from public, anon;

grant execute on function public.catalogue_manager() to authenticated;
grant execute on function public.enregistrer_produit(uuid, uuid, text, numeric, boolean, boolean, int) to authenticated;
grant execute on function public.supprimer_produit(uuid) to authenticated;

commit;

-- Recapitulatif
select u.nom, u.role, public.poste_employe(u) as poste_recu
from public.utilisateurs u
join public.restaurants r on r.id = u.restaurant_id
where r.nom = 'Maquis Demo'
order by u.role, u.nom;

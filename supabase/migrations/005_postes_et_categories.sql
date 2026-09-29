-- 005 - Postes de preparation et categories visibles par les serveuses
-- Prerequis : migrations 001 a 004.
-- Script relancable (idempotent). Tout ou rien (transaction).
--
--   me_activites.poste_preparation : 'cuisine' | 'bar' | 'grill' | 'aucun'
--     'aucun' = pas de preparation (article remis directement) : la ligne est
--     creee deja prete et n'apparait sur aucun ecran de preparation.
--   me_activites.visible_service : l'activite peut etre vendue par les serveuses.
--   utilisateurs.poste : poste d'un compte 'cuisinier' ('cuisine', 'bar', 'grill').
--     Un cuisinier ne recoit QUE les articles de son poste (filtre serveur).
--
-- Configuration demandee :
--   Serveuse : Fast-Food, Bar, Glacier
--   Cuisine  : Fast-Food        Bar : Bar        Grill : Brochettes
--   Mini-Market : vente a la caisse, aucun passage en preparation
--   Glacier : aucun poste (remis directement) - a changer ici si besoin.

begin;

-- -----------------------------------------------------------------------------
-- 1. Colonnes de configuration
-- -----------------------------------------------------------------------------
alter table public.me_activites
  add column if not exists poste_preparation text not null default 'cuisine'
  check (poste_preparation in ('cuisine', 'bar', 'grill', 'aucun'));

alter table public.me_activites
  add column if not exists visible_service boolean not null default true;

alter table public.utilisateurs
  add column if not exists poste text not null default 'cuisine'
  check (poste in ('cuisine', 'bar', 'grill'));

-- Les colonnes ajoutees a utilisateurs doivent rester lisibles (cf. migration 001)
grant select (poste) on public.utilisateurs to authenticated;

-- -----------------------------------------------------------------------------
-- 2. Configuration des 5 activites (tous les etablissements, par nom)
-- -----------------------------------------------------------------------------
update public.me_activites set poste_preparation = 'cuisine', visible_service = true
where lower(nom) like 'fast%';

update public.me_activites set poste_preparation = 'bar', visible_service = true
where lower(nom) like 'bar%';

update public.me_activites set poste_preparation = 'aucun', visible_service = true
where lower(nom) like 'glac%';

update public.me_activites set poste_preparation = 'grill', visible_service = false
where lower(nom) like 'broch%';

update public.me_activites set poste_preparation = 'aucun', visible_service = false
where lower(nom) like 'mini%';

-- -----------------------------------------------------------------------------
-- 3. Carte : une serveuse ne voit que les activites visibles en salle
-- -----------------------------------------------------------------------------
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
  and (v.role::text <> 'serveuse' or a.visible_service)
  order by a.nom, p.nom;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 4. Creation de commande : controle des categories + lignes sans preparation
-- -----------------------------------------------------------------------------
create or replace function public.creer_commande(
  p_commande_id uuid,
  p_type_commande text,
  p_num_table text,
  p_lignes jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
#variable_conflict use_column
declare
  v public.utilisateurs%rowtype;
  v_existante public.commandes%rowtype;
  v_nb_produits int;
  v_nb_valides int;
  v_rupture text;
  v_session uuid;
  v_numero int;
  v_total numeric;
  v_tout_pret boolean;
  v_statut text;
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin']);

  select * into v_existante from public.commandes where id = p_commande_id;
  if found then
    if v_existante.cree_par_id is distinct from v.id then
      raise exception 'COMMANDE_INVALIDE';
    end if;
    return jsonb_build_object(
      'id', v_existante.id,
      'numero', v_existante.numero,
      'total_cfa', round(coalesce(v_existante.total_cfa, 0))::bigint
    );
  end if;

  if p_commande_id is null then
    raise exception 'COMMANDE_INVALIDE';
  end if;
  if p_type_commande is null or p_type_commande not in ('sur_place', 'livraison_emporter') then
    raise exception 'TYPE_COMMANDE_INVALIDE';
  end if;
  if p_lignes is null or jsonb_typeof(p_lignes) <> 'array' or jsonb_array_length(p_lignes) = 0 then
    raise exception 'PANIER_VIDE';
  end if;
  if exists (
    select 1
    from jsonb_to_recordset(p_lignes) as l(produit_id uuid, quantite int)
    where l.produit_id is null or l.quantite is null or l.quantite < 1 or l.quantite > 999
  ) then
    raise exception 'LIGNE_INVALIDE';
  end if;

  create temporary table if not exists tmp_lignes (produit_id uuid primary key, quantite int) on commit drop;
  truncate tmp_lignes;
  insert into tmp_lignes (produit_id, quantite)
  select l.produit_id, sum(l.quantite)::int
  from jsonb_to_recordset(p_lignes) as l(produit_id uuid, quantite int)
  group by l.produit_id;

  select count(*) into v_nb_produits from tmp_lignes;

  -- En vente, dans l'etablissement, et visible en salle pour une serveuse
  perform 1
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where p.id in (select t.produit_id from tmp_lignes t)
  and a.restaurant_id = v.restaurant_id
  and coalesce(p.en_vente, true)
  and (v.role::text <> 'serveuse' or a.visible_service)
  for update of p;
  get diagnostics v_nb_valides = row_count;

  if v_nb_valides <> v_nb_produits then
    raise exception 'PRODUIT_INDISPONIBLE';
  end if;

  select p.nom into v_rupture
  from tmp_lignes t
  join public.produits p on p.id = t.produit_id
  where coalesce(p.suivi_stock, false)
  and coalesce(p.stock_actuel, 0) < t.quantite
  limit 1;

  if v_rupture is not null then
    raise exception 'STOCK_INSUFFISANT:%', v_rupture;
  end if;

  perform pg_advisory_xact_lock(hashtext('session_caisse:' || v.id::text));
  select s.id into v_session
  from public.sessions_caisse s
  where s.serveuse_id = v.id
  and s.statut = 'ouverte'
  order by s.heure_ouverture desc
  limit 1;

  if v_session is null then
    insert into public.sessions_caisse (restaurant_id, serveuse_id)
    values (v.restaurant_id, v.id)
    returning id into v_session;
  end if;

  perform pg_advisory_xact_lock(hashtext('numero_commande:' || v.restaurant_id::text));
  select coalesce(max(c.numero), 0) + 1 into v_numero
  from public.commandes c
  where c.restaurant_id = v.restaurant_id
  and c.created_at >= date_trunc('day', now());

  insert into public.commandes (
    id, restaurant_id, session_caisse_id, cree_par_id,
    type_commande, num_table, statut, numero, total_cfa
  )
  values (
    p_commande_id, v.restaurant_id, v_session, v.id,
    p_type_commande, left(nullif(trim(p_num_table), ''), 20), 'en_attente', v_numero, 0
  );

  -- Articles sans poste de preparation : deja prets
  insert into public.lignes_commande (commande_id, produit_id, quantite, prix_unitaire_cfa, statut_cuisine)
  select p_commande_id, t.produit_id, t.quantite, p.prix_vente_cfa,
         case when a.poste_preparation = 'aucun' then 'prete' else 'en_attente' end
  from tmp_lignes t
  join public.produits p on p.id = t.produit_id
  join public.me_activites a on a.id = p.activite_id;

  update public.produits p
  set stock_actuel = coalesce(p.stock_actuel, 0) - t.quantite
  from tmp_lignes t
  where p.id = t.produit_id
  and coalesce(p.suivi_stock, false);

  select coalesce(sum(lc.quantite * lc.prix_unitaire_cfa), 0),
         bool_and(lc.statut_cuisine = 'prete')
  into v_total, v_tout_pret
  from public.lignes_commande lc
  where lc.commande_id = p_commande_id;

  -- Rien a preparer (ex. vente Mini-Market au comptoir) : remise immediate
  v_statut := case when v_tout_pret then 'servie' else 'en_attente' end;

  update public.commandes set total_cfa = v_total, statut = v_statut where id = p_commande_id;

  return jsonb_build_object('id', p_commande_id, 'numero', v_numero, 'total_cfa', round(v_total)::bigint);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 5. Ecran de preparation : un cuisinier ne recoit QUE les articles de son poste
--    Manager / admin : tous les postes (hors articles sans preparation).
--    Retour : {"poste": "cuisine"|"bar"|"grill"|null, "commandes": [...]}
-- -----------------------------------------------------------------------------
drop function if exists public.commandes_cuisine();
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
  v := public.exiger_employe(array['cuisinier', 'manager', 'admin']);
  v_poste := case when v.role::text = 'cuisinier' then coalesce(v.poste, 'cuisine') end;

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

revoke execute on function public.commandes_cuisine() from public, anon;
grant execute on function public.commandes_cuisine() to authenticated;

-- -----------------------------------------------------------------------------
-- 6. Changement de statut : un cuisinier n'agit que sur les lignes de son poste
-- -----------------------------------------------------------------------------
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
  v := public.exiger_employe(array['cuisinier', 'manager', 'admin']);
  v_poste := case when v.role::text = 'cuisinier' then coalesce(v.poste, 'cuisine') end;

  select * into v_commande
  from public.commandes
  where id = p_commande_id
  and restaurant_id = v.restaurant_id
  for update;

  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;

  -- Un poste ne voit pas les commandes sans article pour lui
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
-- 7. Modification (manager) : articles sans preparation ajoutes deja prets
-- -----------------------------------------------------------------------------
create or replace function public.modifier_commande(p_commande_id uuid, p_lignes jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
  v_nb int;
  v_nb_valides int;
  v_rupture text;
  v_total numeric;
  v_tout_pret boolean;
  v_entame boolean;
  v_statut text;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if c.statut in ('annulee', 'payee') or c.encaisse_le is not null then
    raise exception 'COMMANDE_VERROUILLEE';
  end if;

  if p_lignes is null or jsonb_typeof(p_lignes) <> 'array' or jsonb_array_length(p_lignes) = 0 then
    raise exception 'PANIER_VIDE';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_lignes) as l(produit_id uuid, quantite int)
    where l.produit_id is null or l.quantite is null or l.quantite < 1 or l.quantite > 999
  ) then
    raise exception 'LIGNE_INVALIDE';
  end if;

  create temporary table if not exists tmp_modif (produit_id uuid primary key, quantite int) on commit drop;
  create temporary table if not exists tmp_ancien (produit_id uuid primary key, quantite int) on commit drop;
  truncate tmp_modif;
  truncate tmp_ancien;

  insert into tmp_modif (produit_id, quantite)
  select l.produit_id, sum(l.quantite)::int
  from jsonb_to_recordset(p_lignes) as l(produit_id uuid, quantite int)
  group by l.produit_id;

  insert into tmp_ancien (produit_id, quantite)
  select lc.produit_id, sum(lc.quantite)::int
  from public.lignes_commande lc
  where lc.commande_id = p_commande_id
  group by lc.produit_id;

  select count(*) into v_nb
  from tmp_modif t
  left join tmp_ancien o on o.produit_id = t.produit_id
  where t.quantite > coalesce(o.quantite, 0);

  perform 1
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where p.id in (
    select t.produit_id from tmp_modif t
    left join tmp_ancien o on o.produit_id = t.produit_id
    where t.quantite > coalesce(o.quantite, 0)
  )
  and a.restaurant_id = v.restaurant_id
  and coalesce(p.en_vente, true)
  for update of p;
  get diagnostics v_nb_valides = row_count;

  if v_nb_valides <> v_nb then
    raise exception 'PRODUIT_INDISPONIBLE';
  end if;

  select p.nom into v_rupture
  from tmp_modif t
  left join tmp_ancien o on o.produit_id = t.produit_id
  join public.produits p on p.id = t.produit_id
  where coalesce(p.suivi_stock, false)
  and t.quantite > coalesce(o.quantite, 0)
  and coalesce(p.stock_actuel, 0) < t.quantite - coalesce(o.quantite, 0)
  limit 1;
  if v_rupture is not null then
    raise exception 'STOCK_INSUFFISANT:%', v_rupture;
  end if;

  update public.produits p
  set stock_actuel = coalesce(p.stock_actuel, 0) - d.delta
  from (
    select coalesce(t.produit_id, o.produit_id) as produit_id,
           coalesce(t.quantite, 0) - coalesce(o.quantite, 0) as delta
    from tmp_modif t
    full join tmp_ancien o on o.produit_id = t.produit_id
  ) d
  where p.id = d.produit_id
  and d.delta <> 0
  and coalesce(p.suivi_stock, false);

  delete from public.lignes_commande lc
  where lc.commande_id = p_commande_id
  and lc.produit_id not in (select t.produit_id from tmp_modif t);

  -- Une hausse repart en preparation (sauf articles sans poste)
  update public.lignes_commande lc
  set quantite = t.quantite,
      statut_cuisine = case
        when t.quantite > o.quantite and a.poste_preparation <> 'aucun' then 'en_attente'
        else lc.statut_cuisine
      end
  from tmp_modif t
  join tmp_ancien o on o.produit_id = t.produit_id
  join public.produits p on p.id = t.produit_id
  join public.me_activites a on a.id = p.activite_id
  where lc.commande_id = p_commande_id
  and lc.produit_id = t.produit_id
  and t.quantite <> o.quantite;

  insert into public.lignes_commande (commande_id, produit_id, quantite, prix_unitaire_cfa, statut_cuisine)
  select p_commande_id, t.produit_id, t.quantite, p.prix_vente_cfa,
         case when a.poste_preparation = 'aucun' then 'prete' else 'en_attente' end
  from tmp_modif t
  join public.produits p on p.id = t.produit_id
  join public.me_activites a on a.id = p.activite_id
  where t.produit_id not in (select o.produit_id from tmp_ancien o);

  select coalesce(sum(lc.quantite * lc.prix_unitaire_cfa), 0),
         bool_and(lc.statut_cuisine = 'prete'),
         bool_or(lc.statut_cuisine <> 'en_attente')
  into v_total, v_tout_pret, v_entame
  from public.lignes_commande lc
  where lc.commande_id = p_commande_id;

  v_statut := case
    when v_tout_pret then (case when c.statut = 'servie' then 'servie' else 'prete' end)
    when v_entame then 'en_cuisine'
    else 'en_attente'
  end;

  update public.commandes
  set total_cfa = v_total, statut = v_statut
  where id = p_commande_id;

  return jsonb_build_object('statut', v_statut, 'total_cfa', round(v_total)::bigint);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 8. Comptes de demonstration pour les postes Bar et Grill (Maquis Demo)
--    PIN : Moussa Bar 5555 / Seydou Grill 6666
-- -----------------------------------------------------------------------------
insert into public.utilisateurs (nom, role, poste, code_pin, restaurant_id, actif)
select v.nom, 'cuisinier', v.poste, v.pin, r.id, true
from public.restaurants r
cross join (values
  ('Moussa Bar', 'bar', '5555'),
  ('Seydou Grill', 'grill', '6666')
) as v(nom, poste, pin)
where r.nom = 'Maquis Demo'
and not exists (
  select 1 from public.utilisateurs u
  where u.nom = v.nom and u.restaurant_id = r.id
);

commit;

-- Recapitulatif
select a.nom as activite, a.poste_preparation as poste, a.visible_service as vendue_par_serveuses
from public.me_activites a
join public.restaurants r on r.id = a.restaurant_id
where r.nom = 'Maquis Demo'
order by a.nom;

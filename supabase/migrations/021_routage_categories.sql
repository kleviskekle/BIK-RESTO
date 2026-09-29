-- 021 - Routage par categorie : seuls Fast-Food et Brochettes vont en preparation
-- Prerequis : migrations 001 a 020. Relancable. Tout ou rien (transaction).
--
--   * Fast-Food -> ecran Cuisine (poste 'cuisine') ; Brochettes -> ecran du
--     brochettier (poste 'grill'). Toutes les autres categories (Bar, Glacier,
--     Mini-Market...) passent en 'aucun' : vente directe au comptoir, aucun
--     ticket en preparation.
--   * creer_commande : une commande composee UNIQUEMENT d'articles sans
--     preparation est une vente directe : payee tout de suite (mode choisi :
--     especes par defaut, ou mobile money). Commande mixte : seuls les
--     articles Fast-Food / Brochettes partent en preparation, les autres sont
--     d'office prets ; l'encaissement se fait a la recuperation.
--   * lister_produits_vente : + poste_preparation (l'application sait si le
--     panier est une vente directe).
-- Version 019 de creer_commande + ce cas ; version 015 de lister_produits_vente.

begin;

-- 1. Postes de preparation : Fast-Food (cuisine) et Brochettes (grill) seulement
update public.me_activites
set poste_preparation = 'aucun'
where poste_preparation not in ('cuisine', 'grill', 'aucun');

-- 2. Carte : + poste de preparation de l'article
drop function if exists public.lister_produits_vente();
create or replace function public.lister_produits_vente()
returns table (
  id uuid,
  nom text,
  prix_vente_cfa bigint,
  activite_id uuid,
  activite_nom text,
  stock_actuel int,
  suivi_stock boolean,
  image_url text,
  poste_preparation text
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
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  return query
  select p.id, p.nom::text, round(p.prix_vente_cfa)::bigint, a.id, a.nom::text,
         coalesce(p.stock_actuel, 0), coalesce(p.suivi_stock, false), p.image_url,
         a.poste_preparation::text
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where a.restaurant_id = v.restaurant_id
  and coalesce(p.en_vente, true)
  and not p.archive
  and (v.role::text <> 'serveuse' or a.visible_service)
  and (v.role::text <> 'brochettier' or a.poste_preparation = 'grill')
  order by a.nom, p.nom;
end;
$fn$;

revoke execute on function public.lister_produits_vente() from public, anon;
grant execute on function public.lister_produits_vente() to authenticated;

-- 3. Creation de commande : vente directe si aucun article a preparer
drop function if exists public.creer_commande(uuid, text, text, jsonb);

create or replace function public.creer_commande(
  p_commande_id uuid,
  p_type_commande text,
  p_num_table text,
  p_lignes jsonb,
  p_mode_paiement text default null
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
  v_directe boolean;
  v_mode text := coalesce(nullif(p_mode_paiement, ''), 'espece');
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  if v_mode not in ('espece', 'carte', 'mobile_money') then
    raise exception 'MODE_PAIEMENT_INVALIDE';
  end if;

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

  -- Vente directe : brochettier, ou panier sans aucun article a preparer
  v_directe := v.role::text = 'brochettier' or not exists (
    select 1
    from tmp_lignes t
    join public.produits p on p.id = t.produit_id
    join public.me_activites a on a.id = p.activite_id
    where a.poste_preparation <> 'aucun'
  );

  -- En vente, non archive, dans l'etablissement, et autorise pour le role
  perform 1
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where p.id in (select t.produit_id from tmp_lignes t)
  and a.restaurant_id = v.restaurant_id
  and coalesce(p.en_vente, true)
  and not p.archive
  and (v.role::text <> 'serveuse' or a.visible_service)
  and (v.role::text <> 'brochettier' or a.poste_preparation = 'grill')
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

  -- Vente directe : articles deja remis (aucun passage en preparation)
  insert into public.lignes_commande (commande_id, produit_id, quantite, prix_unitaire_cfa, statut_cuisine)
  select p_commande_id, t.produit_id, t.quantite, p.prix_vente_cfa,
         case when v_directe or a.poste_preparation = 'aucun' then 'prete' else 'en_attente' end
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

  if v_directe then
    -- Vente directe terminee et encaissee
    update public.commandes
    set total_cfa = v_total,
        statut = 'payee',
        encaisse_le = now(),
        encaisse_par_id = v.id,
        mode_paiement = v_mode
    where id = p_commande_id;
  else
    v_statut := case when v_tout_pret then 'servie' else 'en_attente' end;
    update public.commandes set total_cfa = v_total, statut = v_statut where id = p_commande_id;
  end if;

  return jsonb_build_object('id', p_commande_id, 'numero', v_numero, 'total_cfa', round(v_total)::bigint);
end;
$fn$;

revoke execute on function public.creer_commande(uuid, text, text, jsonb, text) from public, anon;
grant execute on function public.creer_commande(uuid, text, text, jsonb, text) to authenticated;

commit;

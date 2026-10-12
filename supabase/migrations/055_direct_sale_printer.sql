-- 055 - Mode Vente Directe (DIRECT_SALE) + Routage imprimante thermique
-- Prérequis : migrations 001 à 054. Relancable. Tout ou rien (transaction).
--
--   * restaurants.type_mode : 'FULL_RESTO' (défaut) ou 'DIRECT_SALE'
--     DIRECT_SALE = mode cafétéria/comptoir : commande → payée en un clic,
--     sans circuit cuisine/KDS. Le manager reste autonome (catalogue, achats,
--     rapports, stock).
--   * produits.printer_target : 'kitchen' | 'bar' | 'caisse'
--     Détermine sur quelle imprimante thermique l'article est routé.
--   * infos_employe() : inclut type_mode dans le JSON restaurant.
--   * mes_restaurants_accessibles() : inclut type_mode.
--   * lister_produits_vente() : inclut printer_target.
--   * vente_directe_express() : RPC POS Express — crée une commande
--     immédiatement à l'état payée (manager DIRECT_SALE).

begin;

-- ── type_mode sur restaurants ─────────────────────────────────────────────────

alter table public.restaurants
  add column if not exists type_mode text not null default 'FULL_RESTO'
    check (type_mode in ('FULL_RESTO', 'DIRECT_SALE'));

-- ── printer_target sur produits ───────────────────────────────────────────────

alter table public.produits
  add column if not exists printer_target text not null default 'kitchen'
    check (printer_target in ('kitchen', 'bar', 'caisse'));

-- Produits des activités Bar/Glacier : par défaut routés sur l'imprimante bar
update public.produits p
set printer_target = 'bar'
from public.me_activites a
where a.id = p.activite_id
  and a.poste_preparation in ('bar', 'glacier')
  and p.printer_target = 'kitchen';

-- ── infos_employe : inclut type_mode dans le JSON restaurant ─────────────────

create or replace function public.infos_employe(u public.utilisateurs)
returns jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  select jsonb_build_object(
    'id', u.id,
    'nom', u.nom,
    'role', u.role,
    'restaurant_id', u.restaurant_id,
    'restaurant', (
      select jsonb_build_object('id', r.id, 'nom', r.nom, 'type_mode', r.type_mode)
      from public.restaurants r where r.id = u.restaurant_id
    )
  )
$fn$;

-- ── mes_restaurants_accessibles : inclut type_mode ───────────────────────────

create or replace function public.mes_restaurants_accessibles()
returns jsonb
language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  return coalesce((
    select jsonb_agg(
      jsonb_build_object('id', r.id, 'nom', r.nom, 'type_mode', r.type_mode)
      order by r.nom
    )
    from public.restaurants r
    where r.id in (select public.mes_restaurants_ids())
  ), '[]'::jsonb);
end;
$fn$;

revoke execute on function public.mes_restaurants_accessibles() from public, anon;
grant  execute on function public.mes_restaurants_accessibles() to   authenticated;

-- ── lister_produits_vente : inclut printer_target ────────────────────────────

drop function if exists public.lister_produits_vente();
create or replace function public.lister_produits_vente()
returns table (
  id               uuid,
  nom              text,
  prix_vente_cfa   bigint,
  activite_id      uuid,
  activite_nom     text,
  stock_actuel     int,
  suivi_stock      boolean,
  image_url        text,
  poste_preparation text,
  printer_target   text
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
  select p.id, p.nom::text, round(p.prix_vente_cfa)::bigint,
         a.id, a.nom::text,
         coalesce(p.stock_actuel, 0), coalesce(p.suivi_stock, false),
         p.image_url, a.poste_preparation::text, p.printer_target::text
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where a.restaurant_id = v.restaurant_id
    and coalesce(p.en_vente, true)
    and not p.archive
    and (v.role::text <> 'serveuse'     or a.visible_service)
    and (v.role::text <> 'brochettier'  or a.poste_preparation = 'grill')
  order by a.nom, p.nom;
end;
$fn$;

revoke execute on function public.lister_produits_vente() from public, anon;
grant  execute on function public.lister_produits_vente() to   authenticated;

-- ── vente_directe_express : POS Express pour DIRECT_SALE ─────────────────────
-- Crée une commande à l'état immédiatement payée (pas de circuit cuisine).
-- Réservé au manager et à l'admin.

drop function if exists public.vente_directe_express(uuid, jsonb, text);
create or replace function public.vente_directe_express(
  p_commande_id    uuid,
  p_lignes         jsonb,
  p_mode_paiement  text default 'espece'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
#variable_conflict use_column
declare
  v              public.utilisateurs%rowtype;
  v_existante    public.commandes%rowtype;
  v_nb_produits  int;
  v_nb_valides   int;
  v_rupture      text;
  v_session      uuid;
  v_numero       int;
  v_total        numeric;
  v_mode         text := coalesce(nullif(p_mode_paiement, ''), 'espece');
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if v_mode not in ('espece', 'carte', 'mobile_money') then
    raise exception 'MODE_PAIEMENT_INVALIDE';
  end if;

  -- Idempotence
  select * into v_existante from public.commandes where id = p_commande_id;
  if found then
    return jsonb_build_object(
      'id',        v_existante.id,
      'numero',    v_existante.numero,
      'total_cfa', round(coalesce(v_existante.total_cfa, 0))::bigint
    );
  end if;

  if p_commande_id is null then raise exception 'COMMANDE_INVALIDE'; end if;
  if p_lignes is null or jsonb_typeof(p_lignes) <> 'array' or jsonb_array_length(p_lignes) = 0 then
    raise exception 'PANIER_VIDE';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_lignes) as l(produit_id uuid, quantite int)
    where l.produit_id is null or l.quantite is null or l.quantite < 1 or l.quantite > 999
  ) then raise exception 'LIGNE_INVALIDE'; end if;

  create temporary table if not exists tmp_lignes_dx (produit_id uuid primary key, quantite int) on commit drop;
  truncate tmp_lignes_dx;
  insert into tmp_lignes_dx (produit_id, quantite)
  select l.produit_id, sum(l.quantite)::int
  from jsonb_to_recordset(p_lignes) as l(produit_id uuid, quantite int)
  group by l.produit_id;

  select count(*) into v_nb_produits from tmp_lignes_dx;

  select count(*) into v_nb_valides
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where p.id in (select t.produit_id from tmp_lignes_dx t)
    and a.restaurant_id = v.restaurant_id
    and coalesce(p.en_vente, true)
    and not p.archive;

  if v_nb_valides <> v_nb_produits then raise exception 'PRODUIT_INDISPONIBLE'; end if;

  select p.nom into v_rupture
  from tmp_lignes_dx t
  join public.produits p on p.id = t.produit_id
  where coalesce(p.suivi_stock, false)
    and coalesce(p.stock_actuel, 0) < t.quantite
  limit 1;
  if v_rupture is not null then raise exception 'STOCK_INSUFFISANT:%', v_rupture; end if;

  -- Session caisse du manager
  perform pg_advisory_xact_lock(hashtext('session_caisse:' || v.id::text));
  select s.id into v_session
  from public.sessions_caisse s
  where s.serveuse_id = v.id and s.statut = 'ouverte'
  order by s.heure_ouverture desc limit 1;
  if v_session is null then
    insert into public.sessions_caisse (restaurant_id, serveuse_id)
    values (v.restaurant_id, v.id)
    returning id into v_session;
  end if;

  -- Numéro journalier
  perform pg_advisory_xact_lock(hashtext('numero_commande:' || v.restaurant_id::text));
  select coalesce(max(c.numero), 0) + 1 into v_numero
  from public.commandes c
  where c.restaurant_id = v.restaurant_id
    and c.created_at >= date_trunc('day', now());

  -- Insertion commande directement à l'état payée
  insert into public.commandes (
    id, restaurant_id, session_caisse_id, cree_par_id,
    type_commande, num_table, statut, numero, total_cfa,
    encaisse_le, encaisse_par_id, mode_paiement
  ) values (
    p_commande_id, v.restaurant_id, v_session, v.id,
    'livraison_emporter', null, 'payee', v_numero, 0,
    now(), v.id, v_mode
  );

  insert into public.lignes_commande (commande_id, produit_id, quantite, prix_unitaire_cfa, statut_cuisine)
  select p_commande_id, t.produit_id, t.quantite, p.prix_vente_cfa, 'prete'
  from tmp_lignes_dx t
  join public.produits p on p.id = t.produit_id;

  -- Décrémenter le stock
  update public.produits p
  set stock_actuel = coalesce(p.stock_actuel, 0) - t.quantite
  from tmp_lignes_dx t
  where p.id = t.produit_id and coalesce(p.suivi_stock, false);

  select coalesce(sum(lc.quantite * lc.prix_unitaire_cfa), 0)
  into v_total
  from public.lignes_commande lc where lc.commande_id = p_commande_id;

  update public.commandes set total_cfa = v_total where id = p_commande_id;

  return jsonb_build_object(
    'id',        p_commande_id,
    'numero',    v_numero,
    'total_cfa', round(v_total)::bigint
  );
end;
$fn$;

revoke execute on function public.vente_directe_express(uuid, jsonb, text) from public, anon;
grant  execute on function public.vente_directe_express(uuid, jsonb, text) to authenticated;

commit;

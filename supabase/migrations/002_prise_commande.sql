-- 002 - Prise de commande (serveuses)
-- Prerequis : migration 001.
-- Toutes les ecritures passent par des fonctions SECURITY DEFINER qui :
--   - verifient l'employe connecte (sessions_employes) et son role ;
--   - lisent les prix EN BASE (jamais ceux envoyes par l'application) ;
--   - gerent le stock, la session de caisse et le numero de commande.
-- Script relancable (idempotent). Tout ou rien (transaction).

begin;

-- Numero lisible, remis a zero chaque jour par etablissement (appel client, cuisine)
alter table public.commandes add column if not exists numero int;

-- -----------------------------------------------------------------------------
-- Helper interne : employe connecte avec un role autorise, sinon erreur.
-- Non executable depuis l'API.
-- -----------------------------------------------------------------------------
create or replace function public.exiger_employe(p_roles text[])
returns public.utilisateurs
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  select u.* into v
  from public.utilisateurs u
  where u.id = public.utilisateur_courant_id()
  and coalesce(u.actif, true);

  if not found then
    raise exception 'NON_CONNECTE';
  end if;
  if not (v.role::text = any (p_roles)) then
    raise exception 'ROLE_INTERDIT';
  end if;
  return v;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Carte : produits en vente de l'etablissement de l'employe
-- Montants FCFA renvoyes en entiers (pas de centimes : 1000 et non 1000.00).
-- -----------------------------------------------------------------------------
drop function if exists public.lister_produits_vente();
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
  order by a.nom, p.nom;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Creation d'une commande
--   p_commande_id : UUID genere par l'application. Si le reseau coupe et que
--                   l'application renvoie la meme commande, elle n'est pas
--                   creee deux fois.
--   p_lignes      : [{"produit_id": "...", "quantite": 2}, ...]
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
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin']);

  -- Idempotence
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

  -- Validation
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

  -- Lignes regroupees par produit
  -- (Supabase interdit les DELETE sans WHERE : on utilise TRUNCATE)
  create temporary table if not exists tmp_lignes (produit_id uuid primary key, quantite int) on commit drop;
  truncate tmp_lignes;
  insert into tmp_lignes (produit_id, quantite)
  select l.produit_id, sum(l.quantite)::int
  from jsonb_to_recordset(p_lignes) as l(produit_id uuid, quantite int)
  group by l.produit_id;

  -- Produits en vente dans cet etablissement, verrouilles pour le stock
  select count(*) into v_nb_produits from tmp_lignes;

  perform 1
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where p.id in (select t.produit_id from tmp_lignes t)
  and a.restaurant_id = v.restaurant_id
  and coalesce(p.en_vente, true)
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

  -- Session de caisse ouverte de l'employe (creee au premier encaissement du service)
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

  -- Numero du jour (UTC) pour l'etablissement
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

  insert into public.lignes_commande (commande_id, produit_id, quantite, prix_unitaire_cfa)
  select p_commande_id, t.produit_id, t.quantite, p.prix_vente_cfa
  from tmp_lignes t
  join public.produits p on p.id = t.produit_id;

  update public.produits p
  set stock_actuel = coalesce(p.stock_actuel, 0) - t.quantite
  from tmp_lignes t
  where p.id = t.produit_id
  and coalesce(p.suivi_stock, false);

  select coalesce(sum(lc.quantite * lc.prix_unitaire_cfa), 0) into v_total
  from public.lignes_commande lc
  where lc.commande_id = p_commande_id;

  update public.commandes set total_cfa = v_total where id = p_commande_id;

  return jsonb_build_object('id', p_commande_id, 'numero', v_numero, 'total_cfa', round(v_total)::bigint);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Suivi : commandes du jour creees par l'employe connecte
-- -----------------------------------------------------------------------------
drop function if exists public.mes_commandes_du_jour();
create or replace function public.mes_commandes_du_jour()
returns table (
  id uuid,
  numero int,
  type_commande text,
  num_table text,
  statut text,
  total_cfa bigint,
  nb_articles int,
  created_at timestamptz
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
  select c.id, c.numero, c.type_commande::text, c.num_table::text, c.statut::text,
         round(coalesce(c.total_cfa, 0))::bigint,
         coalesce((select sum(lc.quantite) from public.lignes_commande lc where lc.commande_id = c.id), 0)::int,
         c.created_at
  from public.commandes c
  where c.cree_par_id = v.id
  and c.created_at >= date_trunc('day', now())
  order by c.created_at desc;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Droits
-- -----------------------------------------------------------------------------
revoke execute on function public.exiger_employe(text[]) from public, anon, authenticated;

revoke execute on function public.lister_produits_vente() from public, anon;
revoke execute on function public.creer_commande(uuid, text, text, jsonb) from public, anon;
revoke execute on function public.mes_commandes_du_jour() from public, anon;

grant execute on function public.lister_produits_vente() to authenticated;
grant execute on function public.creer_commande(uuid, text, text, jsonb) to authenticated;
grant execute on function public.mes_commandes_du_jour() to authenticated;

commit;

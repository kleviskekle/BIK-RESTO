-- 004 - Interface Manager : tableau de bord, annulation, modification,
--       encaissement et cloture de caisse des serveuses.
-- Prerequis : migrations 001 a 003.
-- Script relancable (idempotent). Tout ou rien (transaction).
--
-- Regle d'encaissement : une commande peut etre encaissee avant d'etre servie
-- (fast-food). On enregistre alors encaisse_le + mode_paiement sans toucher au
-- suivi cuisine ; le statut passe a 'payee' quand elle est servie ET encaissee.

begin;

alter table public.commandes add column if not exists encaisse_le timestamptz;
alter table public.commandes add column if not exists encaisse_par_id uuid
  references public.utilisateurs (id) on delete set null;

-- -----------------------------------------------------------------------------
-- Tableau de bord du jour (depuis minuit UTC)
-- -----------------------------------------------------------------------------
create or replace function public.tableau_bord_jour()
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
  jour as (
    select c.* from public.commandes c
    where c.restaurant_id = v.restaurant_id and c.created_at >= v_debut
  ),
  enc as (
    select c.* from public.commandes c
    where c.restaurant_id = v.restaurant_id
    and c.encaisse_le >= v_debut
    and c.statut <> 'annulee'
  ),
  attente as (
    select c.* from public.commandes c
    where c.restaurant_id = v.restaurant_id
    and c.encaisse_le is null
    and c.statut <> 'annulee'
  )
  select jsonb_build_object(
    'ca_encaisse', round(coalesce((select sum(total_cfa) from enc), 0))::bigint,
    'nb_encaissees', (select count(*) from enc),
    'nb_commandes', (select count(*) from jour where statut <> 'annulee'),
    'nb_en_cuisine', (select count(*) from jour where statut in ('en_attente', 'en_cuisine')),
    'nb_annulees', (select count(*) from jour where statut = 'annulee'),
    'montant_annule', round(coalesce((select sum(total_cfa) from jour where statut = 'annulee'), 0))::bigint,
    'nb_a_encaisser', (select count(*) from attente),
    'montant_a_encaisser', round(coalesce((select sum(total_cfa) from attente), 0))::bigint,
    'par_activite', coalesce((
      select jsonb_agg(jsonb_build_object('activite', a.nom, 'montant', round(coalesce(t.m, 0))::bigint)
                       order by coalesce(t.m, 0) desc, a.nom)
      from public.me_activites a
      left join (
        select p.activite_id, sum(lc.quantite * lc.prix_unitaire_cfa) as m
        from enc
        join public.lignes_commande lc on lc.commande_id = enc.id
        join public.produits p on p.id = lc.produit_id
        group by p.activite_id
      ) t on t.activite_id = a.id
      where a.restaurant_id = v.restaurant_id
    ), '[]'::jsonb),
    'par_mode', coalesce((
      select jsonb_agg(jsonb_build_object('mode', t.mode_paiement, 'montant', round(t.m)::bigint, 'nombre', t.n)
                       order by t.m desc)
      from (
        select enc.mode_paiement, sum(enc.total_cfa) as m, count(*) as n
        from enc group by enc.mode_paiement
      ) t
    ), '[]'::jsonb),
    'par_serveuse', coalesce((
      select jsonb_agg(jsonb_build_object('serveuse', t.nom, 'montant', round(t.m)::bigint, 'nombre', t.n)
                       order by t.m desc)
      from (
        select coalesce(u.nom, '?') as nom, sum(enc.total_cfa) as m, count(*) as n
        from enc left join public.utilisateurs u on u.id = enc.cree_par_id
        group by u.nom
      ) t
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Commandes pour le manager : celles du jour + toutes celles non encaissees
-- -----------------------------------------------------------------------------
create or replace function public.commandes_manager()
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

  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc), '[]'::jsonb)
  into v_resultat
  from (
    select
      c.id, c.numero, c.type_commande, c.num_table, c.statut, c.created_at,
      round(coalesce(c.total_cfa, 0))::bigint as total_cfa,
      c.mode_paiement, c.encaisse_le, c.motif_annulation, c.session_caisse_id,
      u.nom as serveuse,
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', lc.id,
                 'produit_id', p.id,
                 'produit', p.nom,
                 'quantite', lc.quantite,
                 'prix_unitaire', round(lc.prix_unitaire_cfa)::bigint,
                 'statut', lc.statut_cuisine
               ) order by p.nom)
        from public.lignes_commande lc
        join public.produits p on p.id = lc.produit_id
        where lc.commande_id = c.id
      ), '[]'::jsonb) as lignes
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    where c.restaurant_id = v.restaurant_id
    and (
      c.created_at >= date_trunc('day', now())
      or (c.encaisse_le is null and c.statut <> 'annulee')
    )
  ) x;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Annulation (motif obligatoire, remise en stock). Impossible si encaissee.
-- -----------------------------------------------------------------------------
create or replace function public.annuler_commande(p_commande_id uuid, p_motif text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if p_motif is null or length(trim(p_motif)) < 3 then
    raise exception 'MOTIF_OBLIGATOIRE';
  end if;

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if c.statut = 'annulee' then
    raise exception 'COMMANDE_CLOTUREE';
  end if;
  if c.encaisse_le is not null or c.statut = 'payee' then
    raise exception 'COMMANDE_ENCAISSEE';
  end if;

  update public.produits p
  set stock_actuel = coalesce(p.stock_actuel, 0) + l.q
  from (
    select lc.produit_id, sum(lc.quantite) as q
    from public.lignes_commande lc
    where lc.commande_id = p_commande_id
    group by lc.produit_id
  ) l
  where p.id = l.produit_id
  and coalesce(p.suivi_stock, false);

  update public.commandes
  set statut = 'annulee', motif_annulation = trim(p_motif)
  where id = p_commande_id;

  return jsonb_build_object('statut', 'annulee');
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Modification des lignes : p_lignes = contenu complet voulu
--   [{"produit_id": "...", "quantite": 2}, ...]
-- Stock ajuste (hausses verifiees), lignes augmentees ou ajoutees renvoyees
-- en cuisine, prix d'origine conserve pour les lignes existantes.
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

  -- Produits ajoutes ou augmentes : doivent etre en vente dans l'etablissement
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

  -- Stock : hausses retirees, baisses et suppressions remises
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

  -- Lignes supprimees
  delete from public.lignes_commande lc
  where lc.commande_id = p_commande_id
  and lc.produit_id not in (select t.produit_id from tmp_modif t);

  -- Quantites modifiees (une hausse repart en cuisine)
  update public.lignes_commande lc
  set quantite = t.quantite,
      statut_cuisine = case when t.quantite > o.quantite then 'en_attente' else lc.statut_cuisine end
  from tmp_modif t
  join tmp_ancien o on o.produit_id = t.produit_id
  where lc.commande_id = p_commande_id
  and lc.produit_id = t.produit_id
  and t.quantite <> o.quantite;

  -- Nouvelles lignes, au prix actuel
  insert into public.lignes_commande (commande_id, produit_id, quantite, prix_unitaire_cfa)
  select p_commande_id, t.produit_id, t.quantite, p.prix_vente_cfa
  from tmp_modif t
  join public.produits p on p.id = t.produit_id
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
-- Encaissement
-- -----------------------------------------------------------------------------
create or replace function public.encaisser_commande(p_commande_id uuid, p_mode_paiement text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
  v_statut text;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if p_mode_paiement is null or p_mode_paiement not in ('espece', 'carte', 'mobile_money') then
    raise exception 'MODE_PAIEMENT_INVALIDE';
  end if;

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if c.statut = 'annulee' then
    raise exception 'COMMANDE_ANNULEE';
  end if;
  if c.encaisse_le is not null or c.statut = 'payee' then
    raise exception 'DEJA_ENCAISSEE';
  end if;

  v_statut := case when c.statut = 'servie' then 'payee' else c.statut end;

  update public.commandes
  set mode_paiement = p_mode_paiement,
      encaisse_le = now(),
      encaisse_par_id = v.id,
      statut = v_statut
  where id = p_commande_id;

  return jsonb_build_object('statut', v_statut);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Cuisine : une commande deja encaissee passe a 'payee' une fois servie
-- (redefinition de la fonction de la migration 003)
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
  v_commande public.commandes%rowtype;
  v_tout_pret boolean;
  v_entame boolean;
  v_nouveau text;
begin
  v := public.exiger_employe(array['cuisinier', 'manager', 'admin']);

  select * into v_commande
  from public.commandes
  where id = p_commande_id
  and restaurant_id = v.restaurant_id
  for update;

  if not found then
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

  update public.lignes_commande
  set statut_cuisine = p_statut
  where commande_id = p_commande_id
  and (p_lignes is null or id = any (p_lignes));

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
-- Sessions de caisse : ouvertes + cloturees aujourd'hui, chiffres en direct
-- -----------------------------------------------------------------------------
create or replace function public.sessions_caisse_manager()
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

  select coalesce(jsonb_agg(to_jsonb(x) order by (x.statut <> 'ouverte'), x.heure_ouverture desc), '[]'::jsonb)
  into v_resultat
  from (
    select
      s.id, s.statut, s.heure_ouverture, s.heure_fermeture,
      u.nom as serveuse,
      m.nom as manager,
      round(coalesce(s.total_theorique_cfa, 0))::bigint as total_theorique,
      round(coalesce(s.total_reel_verse_cfa, 0))::bigint as total_reel,
      round(coalesce(s.ecart_cfa, 0))::bigint as ecart,
      st.nb_commandes, st.especes, st.carte, st.mobile_money,
      st.nb_non_encaissees, st.montant_non_encaisse
    from public.sessions_caisse s
    left join public.utilisateurs u on u.id = s.serveuse_id
    left join public.utilisateurs m on m.id = s.manager_id
    cross join lateral (
      select
        count(*) filter (where c.statut <> 'annulee') as nb_commandes,
        round(coalesce(sum(c.total_cfa) filter (
          where c.encaisse_le is not null and c.statut <> 'annulee' and c.mode_paiement = 'espece'), 0))::bigint as especes,
        round(coalesce(sum(c.total_cfa) filter (
          where c.encaisse_le is not null and c.statut <> 'annulee' and c.mode_paiement = 'carte'), 0))::bigint as carte,
        round(coalesce(sum(c.total_cfa) filter (
          where c.encaisse_le is not null and c.statut <> 'annulee' and c.mode_paiement = 'mobile_money'), 0))::bigint as mobile_money,
        count(*) filter (where c.encaisse_le is null and c.statut <> 'annulee') as nb_non_encaissees,
        round(coalesce(sum(c.total_cfa) filter (
          where c.encaisse_le is null and c.statut <> 'annulee'), 0))::bigint as montant_non_encaisse
      from public.commandes c
      where c.session_caisse_id = s.id
    ) st
    where s.restaurant_id = v.restaurant_id
    and (s.statut = 'ouverte' or s.heure_fermeture >= date_trunc('day', now()))
  ) x;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Cloture d'une caisse de serveuse : le manager saisit les especes comptees.
-- Theorique = commandes de la session encaissees en especes (non annulees).
-- Refusee tant qu'une commande de la session n'est ni encaissee ni annulee.
-- -----------------------------------------------------------------------------
create or replace function public.cloturer_session_caisse(p_session_id uuid, p_montant_reel numeric)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  s public.sessions_caisse%rowtype;
  v_non_encaissees int;
  v_theorique numeric;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if p_montant_reel is null or p_montant_reel < 0 then
    raise exception 'MONTANT_INVALIDE';
  end if;

  select * into s from public.sessions_caisse
  where id = p_session_id and restaurant_id = v.restaurant_id;
  if not found then
    raise exception 'SESSION_INTROUVABLE';
  end if;

  -- Meme verrou que creer_commande : pas de commande pendant la cloture
  perform pg_advisory_xact_lock(hashtext('session_caisse:' || s.serveuse_id::text));

  select * into s from public.sessions_caisse where id = p_session_id for update;
  if s.statut <> 'ouverte' then
    raise exception 'SESSION_DEJA_CLOTUREE';
  end if;

  select count(*) into v_non_encaissees
  from public.commandes c
  where c.session_caisse_id = p_session_id
  and c.encaisse_le is null
  and c.statut <> 'annulee';

  if v_non_encaissees > 0 then
    raise exception 'COMMANDES_NON_ENCAISSEES:%', v_non_encaissees;
  end if;

  select coalesce(sum(c.total_cfa), 0) into v_theorique
  from public.commandes c
  where c.session_caisse_id = p_session_id
  and c.encaisse_le is not null
  and c.statut <> 'annulee'
  and c.mode_paiement = 'espece';

  update public.sessions_caisse
  set statut = 'validee_manager',
      heure_fermeture = now(),
      manager_id = v.id,
      total_theorique_cfa = v_theorique,
      total_reel_verse_cfa = p_montant_reel,
      ecart_cfa = p_montant_reel - v_theorique
  where id = p_session_id;

  return jsonb_build_object(
    'total_theorique', round(v_theorique)::bigint,
    'total_reel', round(p_montant_reel)::bigint,
    'ecart', round(p_montant_reel - v_theorique)::bigint
  );
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Droits
-- -----------------------------------------------------------------------------
revoke execute on function public.tableau_bord_jour() from public, anon;
revoke execute on function public.commandes_manager() from public, anon;
revoke execute on function public.annuler_commande(uuid, text) from public, anon;
revoke execute on function public.modifier_commande(uuid, jsonb) from public, anon;
revoke execute on function public.encaisser_commande(uuid, text) from public, anon;
revoke execute on function public.sessions_caisse_manager() from public, anon;
revoke execute on function public.cloturer_session_caisse(uuid, numeric) from public, anon;

grant execute on function public.tableau_bord_jour() to authenticated;
grant execute on function public.commandes_manager() to authenticated;
grant execute on function public.annuler_commande(uuid, text) to authenticated;
grant execute on function public.modifier_commande(uuid, jsonb) to authenticated;
grant execute on function public.encaisser_commande(uuid, text) to authenticated;
grant execute on function public.sessions_caisse_manager() to authenticated;
grant execute on function public.cloturer_session_caisse(uuid, numeric) to authenticated;

commit;

-- 023 - Encaissement par les vendeurs + arrete de caisse (cloture de journee)
-- Prerequis : migrations 001 a 022. Relancable. Tout ou rien (transaction).
--
--   * encaisser_commande : serveuse, brochettier (leurs propres commandes),
--     manager, admin. L'encaissement est rattache a la personne qui a percu
--     les fonds (encaisse_par_id) et au mode de reglement.
--   * arretes_caisse : un arrete par cloture. Periode = depuis la fin du
--     dernier arrete (a defaut : debut du jour) jusqu'au moment de la cloture.
--   * arrete_caisse_en_cours() : par agent ayant encaisse, theorique especes /
--     mobile money / carte ; commandes non encaissees (reportees).
--   * cloturer_arrete(comptages) : le manager saisit les especes remises par
--     chaque agent ; ecarts calcules et enregistres ; caisses ouvertes
--     cloturees ; nouvelle periode pour le service suivant.
--   * arretes_caisse_historique() : 30 derniers arretes.
--   * tableau_bord_jour : compte depuis le dernier arrete du jour (remise a
--     zero apres cloture). Version 004 + ce point de depart.

begin;

-- -----------------------------------------------------------------------------
-- 1. Encaissement par la personne qui percoit les fonds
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
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  if p_mode_paiement is null or p_mode_paiement not in ('espece', 'carte', 'mobile_money') then
    raise exception 'MODE_PAIEMENT_INVALIDE';
  end if;

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  -- Un vendeur n'encaisse que ses propres commandes
  if v.role::text in ('serveuse', 'brochettier') and c.cree_par_id is distinct from v.id then
    raise exception 'ROLE_INTERDIT';
  end if;
  if c.statut = 'annulee' then
    raise exception 'COMMANDE_ANNULEE';
  end if;
  if c.encaisse_le is not null or c.statut = 'payee' then
    raise exception 'DEJA_ENCAISSEE';
  end if;

  v_statut := case when c.statut in ('servie', 'recuperee') then 'payee' else c.statut end;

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
-- 2. Arretes de caisse
-- -----------------------------------------------------------------------------
create table if not exists public.arretes_caisse (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants (id) on delete cascade,
  debut timestamptz not null,
  fin timestamptz not null,
  cloture_par_id uuid references public.utilisateurs (id),
  cloture_le timestamptz not null default now(),
  nb_encaissements int not null default 0,
  total_encaisse bigint not null default 0,
  total_especes bigint not null default 0,
  total_mobile_money bigint not null default 0,
  total_carte bigint not null default 0,
  total_reel_especes bigint not null default 0,
  ecart_total bigint not null default 0,
  nb_non_encaissees int not null default 0,
  montant_non_encaisse bigint not null default 0,
  agents jsonb not null default '[]'::jsonb
);
create index if not exists arretes_caisse_restaurant_fin on public.arretes_caisse (restaurant_id, fin desc);
alter table public.arretes_caisse enable row level security;

-- Debut de la periode en cours : fin du dernier arrete, a defaut debut du jour.
create or replace function public.debut_periode_caisse(p_restaurant uuid)
returns timestamptz
language sql
stable
security definer
set search_path = public
as $fn$
  select coalesce(
    (select max(a.fin) from public.arretes_caisse a where a.restaurant_id = p_restaurant),
    date_trunc('day', now())
  )
$fn$;

-- Encaissements de la periode, par agent qui a percu les fonds.
create or replace function public.agents_encaissements(p_restaurant uuid, p_debut timestamptz, p_fin timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  select coalesce(jsonb_agg(x order by x.total desc), '[]'::jsonb)
  from (
    select c.encaisse_par_id as agent_id,
           coalesce(u.nom, 'Inconnu') as nom,
           u.role::text as role,
           count(*)::int as nb,
           round(coalesce(sum(c.total_cfa) filter (where c.mode_paiement = 'espece'), 0))::bigint as especes,
           round(coalesce(sum(c.total_cfa) filter (where c.mode_paiement = 'mobile_money'), 0))::bigint as mobile_money,
           round(coalesce(sum(c.total_cfa) filter (where c.mode_paiement = 'carte'), 0))::bigint as carte,
           round(coalesce(sum(c.total_cfa), 0))::bigint as total
    from public.commandes c
    left join public.utilisateurs u on u.id = c.encaisse_par_id
    where c.restaurant_id = p_restaurant
    and c.encaisse_le >= p_debut
    and c.encaisse_le < p_fin
    and c.statut <> 'annulee'
    group by c.encaisse_par_id, u.nom, u.role
  ) x
$fn$;

-- Commandes non encaissees (reportees au service suivant), par vendeur.
create or replace function public.non_encaissees_caisse(p_restaurant uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  select coalesce(jsonb_agg(x order by x.montant desc), '[]'::jsonb)
  from (
    select coalesce(u.nom, 'Inconnu') as nom,
           count(*)::int as nb,
           round(coalesce(sum(c.total_cfa), 0))::bigint as montant
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    where c.restaurant_id = p_restaurant
    and c.encaisse_le is null
    and c.statut <> 'annulee'
    group by u.nom
  ) x
$fn$;

create or replace function public.resume_arrete(a public.arretes_caisse)
returns jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  select jsonb_build_object(
    'id', a.id,
    'debut', a.debut,
    'fin', a.fin,
    'cloture_le', a.cloture_le,
    'cloture_par', (select u.nom from public.utilisateurs u where u.id = a.cloture_par_id),
    'nb_encaissements', a.nb_encaissements,
    'total_encaisse', a.total_encaisse,
    'total_especes', a.total_especes,
    'total_mobile_money', a.total_mobile_money,
    'total_carte', a.total_carte,
    'total_reel_especes', a.total_reel_especes,
    'ecart_total', a.ecart_total,
    'nb_non_encaissees', a.nb_non_encaissees,
    'montant_non_encaisse', a.montant_non_encaisse,
    'agents', a.agents
  )
$fn$;

create or replace function public.arrete_caisse_en_cours()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_debut timestamptz;
  v_dernier public.arretes_caisse%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_debut := public.debut_periode_caisse(v.restaurant_id);

  select * into v_dernier from public.arretes_caisse
  where restaurant_id = v.restaurant_id
  order by fin desc limit 1;

  return jsonb_build_object(
    'debut', v_debut,
    'fin', now(),
    'agents', public.agents_encaissements(v.restaurant_id, v_debut, now()),
    'non_encaissees', public.non_encaissees_caisse(v.restaurant_id),
    'dernier', case when v_dernier.id is null then null else public.resume_arrete(v_dernier) end
  );
end;
$fn$;

-- p_comptages : [{"agent_id": "...", "reel": 45000}, ...] (especes remises)
create or replace function public.cloturer_arrete(p_comptages jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_debut timestamptz;
  v_fin timestamptz := now();
  v_agents jsonb;
  v_lignes jsonb := '[]'::jsonb;
  v_ag jsonb;
  v_reel numeric;
  v_non jsonb;
  a public.arretes_caisse%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if p_comptages is null or jsonb_typeof(p_comptages) <> 'array' then
    raise exception 'COMPTAGE_MANQUANT';
  end if;

  -- Une seule cloture a la fois par etablissement
  perform pg_advisory_xact_lock(hashtext('arrete_caisse:' || v.restaurant_id::text));
  v_debut := public.debut_periode_caisse(v.restaurant_id);
  v_agents := public.agents_encaissements(v.restaurant_id, v_debut, v_fin);

  for v_ag in select * from jsonb_array_elements(v_agents) loop
    select (x ->> 'reel')::numeric into v_reel
    from jsonb_array_elements(p_comptages) x
    where x ->> 'agent_id' = v_ag ->> 'agent_id'
    limit 1;
    if v_reel is null then
      raise exception 'COMPTAGE_MANQUANT';
    end if;
    if v_reel < 0 or v_reel <> round(v_reel) then
      raise exception 'MONTANT_INVALIDE';
    end if;
    v_lignes := v_lignes || jsonb_build_array(v_ag || jsonb_build_object(
      'reel', round(v_reel)::bigint,
      'ecart', round(v_reel)::bigint - (v_ag ->> 'especes')::bigint
    ));
  end loop;

  v_non := public.non_encaissees_caisse(v.restaurant_id);

  insert into public.arretes_caisse (
    restaurant_id, debut, fin, cloture_par_id, cloture_le,
    nb_encaissements, total_encaisse, total_especes, total_mobile_money, total_carte,
    total_reel_especes, ecart_total, nb_non_encaissees, montant_non_encaisse, agents
  )
  select v.restaurant_id, v_debut, v_fin, v.id, v_fin,
         coalesce(sum((l ->> 'nb')::int), 0),
         coalesce(sum((l ->> 'total')::bigint), 0),
         coalesce(sum((l ->> 'especes')::bigint), 0),
         coalesce(sum((l ->> 'mobile_money')::bigint), 0),
         coalesce(sum((l ->> 'carte')::bigint), 0),
         coalesce(sum((l ->> 'reel')::bigint), 0),
         coalesce(sum((l ->> 'ecart')::bigint), 0),
         coalesce((select sum((n ->> 'nb')::int) from jsonb_array_elements(v_non) n), 0),
         coalesce((select sum((n ->> 'montant')::bigint) from jsonb_array_elements(v_non) n), 0),
         v_lignes
  from jsonb_array_elements(v_lignes) l
  returning * into a;

  -- Les caisses ouvertes sont closes : chaque vendeur repart sur une nouvelle caisse
  update public.sessions_caisse
  set statut = 'validee_manager',
      heure_fermeture = v_fin,
      manager_id = v.id
  where restaurant_id = v.restaurant_id
  and statut = 'ouverte';

  return public.resume_arrete(a);
end;
$fn$;

create or replace function public.arretes_caisse_historique()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  return coalesce((
    select jsonb_agg(public.resume_arrete(a) order by a.fin desc)
    from (
      select * from public.arretes_caisse
      where restaurant_id = v.restaurant_id
      order by fin desc
      limit 30
    ) a
  ), '[]'::jsonb);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 3. Tableau de bord : depuis le dernier arrete du jour (remise a zero)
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
  v_debut timestamptz;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_debut := greatest(date_trunc('day', now()), public.debut_periode_caisse(v.restaurant_id));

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
-- 4. Droits
-- -----------------------------------------------------------------------------
revoke execute on function public.debut_periode_caisse(uuid) from public, anon, authenticated;
revoke execute on function public.agents_encaissements(uuid, timestamptz, timestamptz) from public, anon, authenticated;
revoke execute on function public.non_encaissees_caisse(uuid) from public, anon, authenticated;
revoke execute on function public.resume_arrete(public.arretes_caisse) from public, anon, authenticated;

revoke execute on function public.encaisser_commande(uuid, text) from public, anon;
revoke execute on function public.arrete_caisse_en_cours() from public, anon;
revoke execute on function public.cloturer_arrete(jsonb) from public, anon;
revoke execute on function public.arretes_caisse_historique() from public, anon;
revoke execute on function public.tableau_bord_jour() from public, anon;
grant execute on function public.encaisser_commande(uuid, text) to authenticated;
grant execute on function public.arrete_caisse_en_cours() to authenticated;
grant execute on function public.cloturer_arrete(jsonb) to authenticated;
grant execute on function public.arretes_caisse_historique() to authenticated;
grant execute on function public.tableau_bord_jour() to authenticated;

commit;

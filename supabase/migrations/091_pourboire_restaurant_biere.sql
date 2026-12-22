-- 091 - Pourboire en deux parts : restaurant et bière
-- ---------------------------------------------------------------------------
-- Un seul portefeuille Pourboire par serveuse (solde, remises, paie inchangés),
-- mais chaque commande encaissée est créditée en deux parts calculées chacune
-- avec ses propres réglages :
--   * part BIÈRE  : produits des catégories du menu (me_activites) marquées
--                   « bière » par le gérant/admin (par défaut : celles dont le
--                   nom contient « bière » ou s'appelle « Bar ») ;
--   * part RESTAURANT : tous les autres produits.
-- Réglages restaurant = colonnes existantes de pourboire_parametres (081-083).
-- Réglages bière = nouvelles colonnes biere_* (même logique : montant de base,
-- palier du jour, palier par prix). À la mise à jour, la part bière reprend
-- les réglages actuels : rien ne change tant que le gérant ne les modifie pas.
-- Le palier du jour se compte séparément pour chaque part.
-- Part désactivée (montant de base 0) : ses produits ne rapportent rien et ne
-- comptent pas dans les produits du jour.
--
-- pourboire_transactions garde une seule ligne par commande (montant_cfa =
-- total des deux parts) et reçoit le détail par part. Les crédits déjà faits
-- sont détaillés après coup : nombre de produits exact (d'après les lignes de
-- commande), montant réparti au prorata des produits.
-- Les fonctions existantes gardent leur forme (anciennes applis compatibles) ;
-- mon_pourboire et pourboires_equipe renvoient en plus le détail par part.
-- Nouvelles RPC : enregistrer_parametres_pourboire_biere,
-- definir_part_pourboire_activite.
-- Prérequis : 081-083. Idempotente.
-- ---------------------------------------------------------------------------

-- ============================================================================
-- 1. SCHÉMA
-- ============================================================================

create table if not exists public.pourboire_parts_activites (
  activite_id     uuid primary key references public.me_activites(id) on delete cascade,
  restaurant_id   uuid not null references public.restaurants(id) on delete cascade,
  part            text not null check (part in ('restaurant', 'biere')),
  modifie_par_id  uuid references public.utilisateurs(id),
  modifie_le      timestamptz not null default now()
);
alter table public.pourboire_parts_activites enable row level security;

-- Catégories « bière » par défaut (une seule fois : on ne touche pas à ce que
-- le gérant a déjà choisi).
insert into public.pourboire_parts_activites (activite_id, restaurant_id, part)
select a.id, a.restaurant_id, 'biere'
from public.me_activites a
where a.restaurant_id is not null
  and (lower(a.nom) ~ 'bi[eèé]re' or lower(trim(a.nom)) in ('bar', 'bars'))
on conflict (activite_id) do nothing;

alter table public.pourboire_parametres
  add column if not exists biere_montant_par_produit_cfa int,
  add column if not exists biere_palier_produits int,
  add column if not exists biere_montant_au_dela_cfa int,
  add column if not exists biere_seuil_prix_cfa int,
  add column if not exists biere_montant_produit_cher_cfa int;

-- La part bière reprend les réglages actuels du restaurant.
update public.pourboire_parametres
   set biere_montant_par_produit_cfa  = montant_par_produit_cfa,
       biere_palier_produits          = palier_produits,
       biere_montant_au_dela_cfa      = montant_au_dela_cfa,
       biere_seuil_prix_cfa           = seuil_prix_cfa,
       biere_montant_produit_cher_cfa = montant_produit_cher_cfa
 where biere_montant_par_produit_cfa is null;

alter table public.pourboire_parametres
  alter column biere_montant_par_produit_cfa  set default 15,
  alter column biere_palier_produits          set default 30,
  alter column biere_montant_au_dela_cfa      set default 25,
  alter column biere_seuil_prix_cfa           set default 5000,
  alter column biere_montant_produit_cher_cfa set default 25,
  alter column biere_montant_par_produit_cfa  set not null,
  alter column biere_palier_produits          set not null,
  alter column biere_montant_au_dela_cfa      set not null,
  alter column biere_seuil_prix_cfa           set not null,
  alter column biere_montant_produit_cher_cfa set not null;

do $$ begin
  alter table public.pourboire_parametres
    add constraint pourboire_parametres_biere_chk
    check (biere_montant_par_produit_cfa between 0 and 1000
       and biere_palier_produits between 0 and 1000
       and biere_montant_au_dela_cfa between 0 and 1000
       and biere_seuil_prix_cfa between 0 and 1000000
       and biere_montant_produit_cher_cfa between 0 and 5000);
exception when duplicate_object then null; end $$;

alter table public.pourboire_transactions
  add column if not exists nb_produits_restaurant int not null default 0,
  add column if not exists nb_produits_biere      int not null default 0,
  add column if not exists montant_restaurant_cfa int not null default 0,
  add column if not exists montant_biere_cfa      int not null default 0;

-- Détail des crédits déjà faits (une seule fois : lignes encore sans détail).
with lignes as (
  select t.id,
         coalesce(sum(lc.quantite) filter (where pa.part = 'biere'), 0)::int as nb_b
  from public.pourboire_transactions t
  join public.lignes_commande lc
    on lc.commande_id = t.commande_id and coalesce(lc.prix_unitaire_cfa, 0) > 0
  left join public.produits p on p.id = lc.produit_id
  left join public.pourboire_parts_activites pa on pa.activite_id = p.activite_id
  where t.type = 'pourboire' and t.nb_produits > 0
    and t.nb_produits_restaurant = 0 and t.nb_produits_biere = 0
  group by t.id
), detail as (
  select t.id,
         least(l.nb_b, t.nb_produits) as nb_b,
         t.nb_produits - least(l.nb_b, t.nb_produits) as nb_r,
         round(t.montant_cfa::numeric * least(l.nb_b, t.nb_produits) / t.nb_produits)::int as m_b
  from public.pourboire_transactions t
  join lignes l on l.id = t.id
)
update public.pourboire_transactions t
   set nb_produits_biere = d.nb_b,
       nb_produits_restaurant = d.nb_r,
       montant_biere_cfa = d.m_b,
       montant_restaurant_cfa = t.montant_cfa - d.m_b
  from detail d
 where t.id = d.id;

-- Crédits sans lignes retrouvées : tout en restaurant.
update public.pourboire_transactions
   set nb_produits_restaurant = nb_produits,
       montant_restaurant_cfa = montant_cfa
 where type = 'pourboire' and nb_produits > 0
   and nb_produits_restaurant = 0 and nb_produits_biere = 0;

-- Annulations : l'inverse exact du crédit annulé.
update public.pourboire_transactions a
   set nb_produits_restaurant = -c.nb_produits_restaurant,
       nb_produits_biere      = -c.nb_produits_biere,
       montant_restaurant_cfa = -c.montant_restaurant_cfa,
       montant_biere_cfa      = -c.montant_biere_cfa
  from public.pourboire_transactions c
 where a.type = 'annulation' and c.type = 'pourboire'
   and c.commande_id = a.commande_id
   and a.nb_produits_restaurant = 0 and a.nb_produits_biere = 0
   and (c.nb_produits_restaurant <> 0 or c.nb_produits_biere <> 0);

-- ============================================================================
-- 2. HELPERS (non exposés)
-- ============================================================================

-- Part d'un produit : 'biere' si sa catégorie est marquée bière, sinon
-- 'restaurant'.
create or replace function public.pourboire_part_produit(p_produit uuid)
returns text
language sql stable security definer set search_path = public
as $fn$
  select coalesce((
    select pa.part from public.produits p
    join public.pourboire_parts_activites pa on pa.activite_id = p.activite_id
    where p.id = p_produit), 'restaurant');
$fn$;
revoke execute on function public.pourboire_part_produit(uuid) from public, anon, authenticated;

-- Réglages d'une part (valeurs par défaut si aucun réglage).
create or replace function public.pourboire_reglages_part(p_restaurant uuid, p_part text)
returns jsonb
language sql stable security definer set search_path = public
as $fn$
  select case when p_part = 'biere' then
    jsonb_build_object(
      'montant_par_produit_cfa', coalesce(pp.biere_montant_par_produit_cfa, 15),
      'palier_produits', coalesce(pp.biere_palier_produits, 30),
      'montant_au_dela_cfa', coalesce(pp.biere_montant_au_dela_cfa, 25),
      'seuil_prix_cfa', coalesce(pp.biere_seuil_prix_cfa, 5000),
      'montant_produit_cher_cfa', coalesce(pp.biere_montant_produit_cher_cfa, 25))
  else
    jsonb_build_object(
      'montant_par_produit_cfa', coalesce(pp.montant_par_produit_cfa, 15),
      'palier_produits', coalesce(pp.palier_produits, 30),
      'montant_au_dela_cfa', coalesce(pp.montant_au_dela_cfa, 25),
      'seuil_prix_cfa', coalesce(pp.seuil_prix_cfa, 5000),
      'montant_produit_cher_cfa', coalesce(pp.montant_produit_cher_cfa, 25))
  end
  from (select 1) x
  left join public.pourboire_parametres pp on pp.restaurant_id = p_restaurant;
$fn$;
revoke execute on function public.pourboire_reglages_part(uuid, text) from public, anon, authenticated;

-- Pourboire d'une part pour une commande (même règles que 082) :
-- p_deja = produits de cette part déjà crédités aujourd'hui.
create or replace function public.pourboire_calcul_part(
  p_commande uuid, p_part text, p_reglages jsonb, p_deja int,
  out nb int, out montant int, out nb_haut int, out nb_cher int)
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v_base    int := coalesce((p_reglages->>'montant_par_produit_cfa')::int, 0);
  v_palier  int := coalesce((p_reglages->>'palier_produits')::int, 0);
  v_au_dela int := coalesce((p_reglages->>'montant_au_dela_cfa')::int, 0);
  v_seuil   int := coalesce((p_reglages->>'seuil_prix_cfa')::int, 0);
  v_cher    int := coalesce((p_reglages->>'montant_produit_cher_cfa')::int, 0);
  v_places  int;
begin
  nb := 0; montant := 0; nb_haut := 0; nb_cher := 0;
  if v_base <= 0 then
    return;  -- part désactivée
  end if;
  if v_au_dela <= 0 then v_palier := 0; end if;
  if v_seuil <= 0 then v_cher := 0; end if;

  select coalesce(sum(lc.quantite), 0)::int into nb
  from public.lignes_commande lc
  where lc.commande_id = p_commande
    and coalesce(lc.prix_unitaire_cfa, 0) > 0
    and public.pourboire_part_produit(lc.produit_id) = p_part;
  if nb <= 0 then
    nb := 0;
    return;
  end if;

  v_places := case when v_palier > 0 then greatest(v_palier - coalesce(p_deja, 0), 0) else nb end;

  with unites as (
    select lc.prix_unitaire_cfa as prix,
           row_number() over (order by lc.prix_unitaire_cfa, lc.id, g) as rang
    from public.lignes_commande lc
    cross join lateral generate_series(1, lc.quantite) g
    where lc.commande_id = p_commande
      and coalesce(lc.prix_unitaire_cfa, 0) > 0
      and public.pourboire_part_produit(lc.produit_id) = p_part
  ), gains as (
    select case when u.rang <= v_places then v_base else v_au_dela end as g_jour,
           case when v_cher > 0 and u.prix >= v_seuil then v_cher else 0 end as g_prix,
           u.rang
    from unites u
  )
  select coalesce(sum(greatest(g_jour, g_prix)), 0)::int,
         count(*) filter (where rang > v_places and v_au_dela >= g_prix)::int,
         count(*) filter (where g_prix > g_jour)::int
    into montant, nb_haut, nb_cher
  from gains;
end;
$fn$;
revoke execute on function public.pourboire_calcul_part(uuid, text, jsonb, int) from public, anon, authenticated;

-- ============================================================================
-- 3. CRÉDIT À L'ENCAISSEMENT (remplace la version 082)
-- ============================================================================

create or replace function public.pourboire_synchroniser_commande(p_commande_id uuid)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  c        public.commandes%rowtype;
  v_role   text;
  v_debut  timestamptz := date_trunc('day', now() at time zone 'Africa/Lome') at time zone 'Africa/Lome';
  v_credit public.pourboire_transactions%rowtype;
  v_deja_r int;
  v_deja_b int;
  r        record;
  b        record;
  v_nb     int;
  v_haut   int;
  v_cher   int;
begin
  select * into c from public.commandes where id = p_commande_id;
  if not found then
    return;
  end if;

  if c.statut = 'annulee' then
    select * into v_credit from public.pourboire_transactions
     where commande_id = c.id and type = 'pourboire';
    if found and v_credit.montant_cfa <> 0 then
      insert into public.pourboire_transactions
        (utilisateur_id, restaurant_id, commande_id, type, nb_produits,
         montant_unitaire_cfa, montant_cfa, description,
         nb_produits_restaurant, nb_produits_biere, montant_restaurant_cfa, montant_biere_cfa)
      values (v_credit.utilisateur_id, v_credit.restaurant_id, c.id, 'annulation',
              -v_credit.nb_produits, v_credit.montant_unitaire_cfa, -v_credit.montant_cfa,
              'Commande n°' || coalesce(c.numero::text, '?') || ' annulée',
              -v_credit.nb_produits_restaurant, -v_credit.nb_produits_biere,
              -v_credit.montant_restaurant_cfa, -v_credit.montant_biere_cfa)
      on conflict do nothing;
    end if;
    return;
  end if;

  if not (c.statut = 'payee' or c.encaisse_le is not null) then
    return;
  end if;

  select u.role::text into v_role from public.utilisateurs u where u.id = c.cree_par_id;
  if v_role is distinct from 'serveuse' then
    return;
  end if;

  -- Déjà crédité : rien à refaire (évite aussi un recalcul inutile).
  if exists (select 1 from public.pourboire_transactions
             where commande_id = c.id and type = 'pourboire') then
    return;
  end if;

  -- Sérialise les crédits d'une même serveuse (calcul des paliers)
  perform pg_advisory_xact_lock(hashtext('pourboire:' || c.cree_par_id::text));

  select coalesce(sum(t.nb_produits_restaurant), 0)::int,
         coalesce(sum(t.nb_produits_biere), 0)::int
    into v_deja_r, v_deja_b
  from public.pourboire_transactions t
  where t.utilisateur_id = c.cree_par_id and t.restaurant_id = c.restaurant_id
    and t.type in ('pourboire', 'annulation') and t.cree_le >= v_debut;

  select * into r from public.pourboire_calcul_part(
    c.id, 'restaurant', public.pourboire_reglages_part(c.restaurant_id, 'restaurant'), v_deja_r);
  select * into b from public.pourboire_calcul_part(
    c.id, 'biere', public.pourboire_reglages_part(c.restaurant_id, 'biere'), v_deja_b);

  v_nb := r.nb + b.nb;
  if v_nb <= 0 or r.montant + b.montant <= 0 then
    return;
  end if;
  v_haut := r.nb_haut + b.nb_haut;
  v_cher := r.nb_cher + b.nb_cher;

  insert into public.pourboire_transactions
    (utilisateur_id, restaurant_id, commande_id, type, nb_produits,
     montant_unitaire_cfa, montant_cfa, description,
     nb_produits_restaurant, nb_produits_biere, montant_restaurant_cfa, montant_biere_cfa)
  values (c.cree_par_id, c.restaurant_id, c.id, 'pourboire', v_nb,
          public.pourboire_montant(c.restaurant_id), r.montant + b.montant,
          'Commande n°' || coalesce(c.numero::text, '?') || ' · '
            || concat_ws(' + ',
                 case when r.nb > 0 then r.nb || ' restaurant' end,
                 case when b.nb > 0 then b.nb || ' bière' || case when b.nb > 1 then 's' else '' end end)
            || case when v_haut > 0 or v_cher > 0 then
                 ' (' || concat_ws(', ',
                   case when v_haut > 0 then v_haut || ' au palier du jour' end,
                   case when v_cher > 0 then v_cher || ' produit' || case when v_cher > 1 then 's' else '' end
                                         || ' cher' || case when v_cher > 1 then 's' else '' end end)
                 || ')' else '' end,
          r.nb, b.nb, r.montant, b.montant)
  on conflict do nothing;
end;
$fn$;
revoke execute on function public.pourboire_synchroniser_commande(uuid) from public, anon, authenticated;

-- ============================================================================
-- 4. RPC SERVEUSE : mon_pourboire (+ détail par part)
-- ============================================================================

create or replace function public.mon_pourboire()
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v       public.utilisateurs%rowtype;
  v_debut timestamptz := date_trunc('day', now() at time zone 'Africa/Lome') at time zone 'Africa/Lome';
  v_jour  record;
  v_rest  jsonb;
  v_biere jsonb;
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin', 'brochettier']);
  v_rest  := public.pourboire_reglages_part(v.restaurant_id, 'restaurant');
  v_biere := public.pourboire_reglages_part(v.restaurant_id, 'biere');

  select coalesce(sum(t.montant_cfa), 0)::int as jour_cfa,
         coalesce(sum(t.nb_produits), 0)::int as produits_jour,
         coalesce(sum(t.montant_restaurant_cfa), 0)::int as jour_r,
         coalesce(sum(t.nb_produits_restaurant), 0)::int as produits_r,
         coalesce(sum(t.montant_biere_cfa), 0)::int as jour_b,
         coalesce(sum(t.nb_produits_biere), 0)::int as produits_b
    into v_jour
  from public.pourboire_transactions t
  where t.utilisateur_id = v.id and t.restaurant_id = v.restaurant_id
    and t.type in ('pourboire', 'annulation') and t.cree_le >= v_debut;

  return jsonb_build_object(
    'eligible', v.role::text = 'serveuse',
    'solde', coalesce((select sum(t.montant_cfa) from public.pourboire_transactions t
                       where t.utilisateur_id = v.id and t.restaurant_id = v.restaurant_id), 0)::int,
    'jour_cfa', v_jour.jour_cfa,
    'produits_jour', v_jour.produits_jour,
    -- Réglages restaurant aux anciennes clés (anciennes applis)
    'montant_par_produit_cfa', (v_rest->>'montant_par_produit_cfa')::int,
    'palier_produits', (v_rest->>'palier_produits')::int,
    'montant_au_dela_cfa', (v_rest->>'montant_au_dela_cfa')::int,
    'seuil_prix_cfa', (v_rest->>'seuil_prix_cfa')::int,
    'montant_produit_cher_cfa', (v_rest->>'montant_produit_cher_cfa')::int,
    'restaurant', v_rest || jsonb_build_object('jour_cfa', v_jour.jour_r, 'produits_jour', v_jour.produits_r),
    'biere', v_biere || jsonb_build_object('jour_cfa', v_jour.jour_b, 'produits_jour', v_jour.produits_b),
    'activites_biere', coalesce((
      select jsonb_agg(pa.activite_id::text) from public.pourboire_parts_activites pa
      where pa.restaurant_id = v.restaurant_id and pa.part = 'biere'), '[]'::jsonb),
    'palier_ventes_cfa', coalesce((select pp.palier_ventes_cfa from public.pourboire_parametres pp
                                   where pp.restaurant_id = v.restaurant_id), 25000),
    'ventes_jour_cfa', coalesce((select round(sum(c.total_cfa)) from public.commandes c
                                 where c.cree_par_id = v.id and c.restaurant_id = v.restaurant_id
                                   and c.statut <> 'annulee' and c.encaisse_le >= v_debut), 0)::int,
    'transactions', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', t.id::text, 'type', t.type, 'montant_cfa', t.montant_cfa,
               'nb_produits', t.nb_produits, 'description', t.description,
               'montant_restaurant_cfa', t.montant_restaurant_cfa,
               'montant_biere_cfa', t.montant_biere_cfa,
               'cree_le', to_char(t.cree_le at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
               'commande_id', t.commande_id::text) order by t.cree_le desc)
      from (select * from public.pourboire_transactions
            where utilisateur_id = v.id and restaurant_id = v.restaurant_id
            order by cree_le desc limit 30) t), '[]'::jsonb)
  );
end;
$fn$;
revoke execute on function public.mon_pourboire() from public, anon;
grant  execute on function public.mon_pourboire() to authenticated;

-- ============================================================================
-- 5. RPC MANAGER / ADMIN
-- ============================================================================

create or replace function public.pourboires_equipe()
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v       public.utilisateurs%rowtype;
  v_debut timestamptz := date_trunc('day', now() at time zone 'Africa/Lome') at time zone 'Africa/Lome';
  v_rest  jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest := public.pourboire_reglages_part(v.restaurant_id, 'restaurant');

  return jsonb_build_object(
    'montant_par_produit_cfa', (v_rest->>'montant_par_produit_cfa')::int,
    'palier_produits', (v_rest->>'palier_produits')::int,
    'montant_au_dela_cfa', (v_rest->>'montant_au_dela_cfa')::int,
    'seuil_prix_cfa', (v_rest->>'seuil_prix_cfa')::int,
    'montant_produit_cher_cfa', (v_rest->>'montant_produit_cher_cfa')::int,
    'palier_ventes_cfa', coalesce((select pp.palier_ventes_cfa from public.pourboire_parametres pp
                                   where pp.restaurant_id = v.restaurant_id), 25000),
    'biere', public.pourboire_reglages_part(v.restaurant_id, 'biere'),
    'activites', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a.id::text, 'nom', a.nom, 'icone', a.icone,
               'part', coalesce(pa.part, 'restaurant')) order by a.nom)
      from public.me_activites a
      left join public.pourboire_parts_activites pa on pa.activite_id = a.id
      where a.restaurant_id = v.restaurant_id), '[]'::jsonb),
    'serveuses', coalesce((
      select jsonb_agg(x order by x->>'nom')
      from (
        select jsonb_build_object(
          'id', u.id::text,
          'nom', coalesce(nullif(trim(concat_ws(' ', u.prenom, u.nom_famille)), ''), u.nom),
          'actif', coalesce(u.actif, true),
          'solde', coalesce(sum(t.montant_cfa), 0)::int,
          'jour_cfa', coalesce(sum(t.montant_cfa) filter (
                        where t.type in ('pourboire', 'annulation') and t.cree_le >= v_debut), 0)::int,
          'produits_jour', coalesce(sum(t.nb_produits) filter (
                        where t.type in ('pourboire', 'annulation') and t.cree_le >= v_debut), 0)::int,
          'jour_restaurant_cfa', coalesce(sum(t.montant_restaurant_cfa) filter (
                        where t.type in ('pourboire', 'annulation') and t.cree_le >= v_debut), 0)::int,
          'jour_biere_cfa', coalesce(sum(t.montant_biere_cfa) filter (
                        where t.type in ('pourboire', 'annulation') and t.cree_le >= v_debut), 0)::int,
          'semaine_cfa', coalesce(sum(t.montant_cfa) filter (
                        where t.type in ('pourboire', 'annulation')
                          and t.cree_le >= v_debut - interval '6 days'), 0)::int,
          'semaine_restaurant_cfa', coalesce(sum(t.montant_restaurant_cfa) filter (
                        where t.type in ('pourboire', 'annulation')
                          and t.cree_le >= v_debut - interval '6 days'), 0)::int,
          'semaine_biere_cfa', coalesce(sum(t.montant_biere_cfa) filter (
                        where t.type in ('pourboire', 'annulation')
                          and t.cree_le >= v_debut - interval '6 days'), 0)::int,
          'total_paye_cfa', coalesce(-sum(t.montant_cfa) filter (where t.type = 'paiement'), 0)::int,
          'dernier_paiement_le', to_char(max(t.cree_le) filter (where t.type = 'paiement')
                                   at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
        ) as x
        from public.utilisateurs u
        left join public.pourboire_transactions t
          on t.utilisateur_id = u.id and t.restaurant_id = v.restaurant_id
        where u.restaurant_id = v.restaurant_id
          and u.role::text = 'serveuse'
        group by u.id
        having coalesce(u.actif, true) or coalesce(sum(t.montant_cfa), 0) <> 0
      ) s), '[]'::jsonb)
  );
end;
$fn$;
revoke execute on function public.pourboires_equipe() from public, anon;
grant  execute on function public.pourboires_equipe() to authenticated;

-- Réglages de la part bière (mêmes bornes que la part restaurant).
create or replace function public.enregistrer_parametres_pourboire_biere(
  p_montant int, p_palier int, p_montant_au_dela int,
  p_seuil_prix int, p_montant_produit_cher int)
returns void
language plpgsql security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if p_montant is null or p_montant < 0 or p_montant > 1000
     or p_palier is null or p_palier < 0 or p_palier > 1000
     or p_montant_au_dela is null or p_montant_au_dela < 0 or p_montant_au_dela > 1000
     or p_seuil_prix is null or p_seuil_prix < 0 or p_seuil_prix > 1000000
     or p_montant_produit_cher is null or p_montant_produit_cher < 0 or p_montant_produit_cher > 5000 then
    raise exception 'MONTANT_INVALIDE';
  end if;
  insert into public.pourboire_parametres
    (restaurant_id, biere_montant_par_produit_cfa, biere_palier_produits, biere_montant_au_dela_cfa,
     biere_seuil_prix_cfa, biere_montant_produit_cher_cfa, modifie_par_id, modifie_le)
  values (v.restaurant_id, p_montant, p_palier, p_montant_au_dela,
          p_seuil_prix, p_montant_produit_cher, v.id, now())
  on conflict (restaurant_id) do update
    set biere_montant_par_produit_cfa = excluded.biere_montant_par_produit_cfa,
        biere_palier_produits = excluded.biere_palier_produits,
        biere_montant_au_dela_cfa = excluded.biere_montant_au_dela_cfa,
        biere_seuil_prix_cfa = excluded.biere_seuil_prix_cfa,
        biere_montant_produit_cher_cfa = excluded.biere_montant_produit_cher_cfa,
        modifie_par_id = excluded.modifie_par_id,
        modifie_le = excluded.modifie_le;
end;
$fn$;
revoke execute on function public.enregistrer_parametres_pourboire_biere(int, int, int, int, int) from public, anon;
grant  execute on function public.enregistrer_parametres_pourboire_biere(int, int, int, int, int) to authenticated;

-- Range une catégorie du menu dans la part 'restaurant' ou 'biere'
-- (pour les prochaines commandes encaissées).
create or replace function public.definir_part_pourboire_activite(p_activite_id uuid, p_part text)
returns void
language plpgsql security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if p_part is null or p_part not in ('restaurant', 'biere') then
    raise exception 'PART_INVALIDE';
  end if;
  if not exists (select 1 from public.me_activites a
                 where a.id = p_activite_id and a.restaurant_id = v.restaurant_id) then
    raise exception 'ACTIVITE_INTROUVABLE';
  end if;
  insert into public.pourboire_parts_activites (activite_id, restaurant_id, part, modifie_par_id, modifie_le)
  values (p_activite_id, v.restaurant_id, p_part, v.id, now())
  on conflict (activite_id) do update
    set part = excluded.part,
        modifie_par_id = excluded.modifie_par_id,
        modifie_le = excluded.modifie_le;
end;
$fn$;
revoke execute on function public.definir_part_pourboire_activite(uuid, text) from public, anon;
grant  execute on function public.definir_part_pourboire_activite(uuid, text) to authenticated;

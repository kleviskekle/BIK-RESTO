-- 079 - Suggestions « haute conversion »
-- ---------------------------------------------------------------------------
-- 1. Apprentissage sur les conversions RÉELLES (affiché -> accepté -> encaissé)
--    par paire (produit déclencheur -> produit suggéré), par tranche horaire
--    et type de jour, lissé bayésien ; pénalité douce + rotation sur refus.
-- 2. Contexte : heure de pointe (articles rapides) vs soirée calme (plats
--    complets / à partager) ; complémentarité du panier.
-- 3. Combinés intelligents : plat sans boisson / sans accompagnement ->
--    combo vérifié en stock, AUCUNE remise client (prix normal), commission
--    dédiée, marge nette > marge minimale après commission.
-- 4. Wallet sécurisé : commission « en attente » -> « créditée » uniquement à
--    l'encaissement (trigger sur commandes), annulée si l'article est retiré
--    ou la commande annulée (extourne si déjà créditée). Montants recalculés
--    côté serveur (le client n'impose plus le montant).
-- 5. Pilotage manager : paramètres (objectif du jour, groupe témoin A/B,
--    commission combo, marge min), boosts temporaires de commission,
--    tableau de bord « Ventes suggérées ».
--
-- Corrige aussi les versions 076 de suggestion_produits (colonnes
-- a.poste / a.created_at inexistantes) et stats_suggestions_manager
-- (a.prix_vente_cfa inexistant) qui échouaient à l'exécution.
-- Prérequis : migrations 001-078. Idempotente.
-- ---------------------------------------------------------------------------

-- ============================================================================
-- 0. INDEX manquants (scoring sur l'historique)
-- ============================================================================
create index if not exists idx_lignes_commande_commande on public.lignes_commande(commande_id);
create index if not exists idx_lignes_commande_produit  on public.lignes_commande(produit_id);
create index if not exists idx_commandes_resto_cree     on public.commandes(restaurant_id, created_at desc);

-- ============================================================================
-- 1. SCHÉMA
-- ============================================================================

-- Paramètres par établissement
create table if not exists public.suggestion_parametres (
  restaurant_id             uuid primary key references public.restaurants(id) on delete cascade,
  objectif_journalier_cfa   int     not null default 2000 check (objectif_journalier_cfa >= 0),
  ab_controle_percent       int     not null default 10   check (ab_controle_percent between 0 and 50),
  combo_commission_percent  numeric(5,2) not null default 5 check (combo_commission_percent between 0 and 50),
  commission_defaut_percent numeric(5,2) not null default 0 check (commission_defaut_percent between 0 and 50),
  marge_min_cfa             int     not null default 100  check (marge_min_cfa >= 1),
  taux_cout_defaut_percent  int     not null default 65   check (taux_cout_defaut_percent between 1 and 100),
  combos_actifs             bool    not null default true,
  modifie_le                timestamptz not null default now()
);
alter table public.suggestion_parametres enable row level security;

-- Boosts temporaires (forte marge, nouveau menu, produit à écouler)
create table if not exists public.suggestion_boosts (
  id                        uuid primary key default gen_random_uuid(),
  restaurant_id             uuid not null references public.restaurants(id) on delete cascade,
  produit_id                uuid not null references public.produits(id) on delete cascade,
  motif                     text not null default 'marge'
                              check (motif in ('marge','nouveau','destockage','autre')),
  commission_bonus_percent  numeric(5,2) not null default 0 check (commission_bonus_percent between 0 and 50),
  commission_bonus_cfa      int not null default 0 check (commission_bonus_cfa >= 0),
  priorite_bonus            numeric(4,2) not null default 0.5 check (priorite_bonus between 0 and 3),
  debut                     timestamptz not null default now(),
  fin                       timestamptz not null,
  actif                     bool not null default true,
  cree_par_id               uuid references public.utilisateurs(id),
  cree_le                   timestamptz not null default now(),
  check (fin > debut)
);
create index if not exists idx_suggestion_boosts_actifs
  on public.suggestion_boosts(restaurant_id, produit_id) where actif;
alter table public.suggestion_boosts enable row level security;

-- Attributions : cycle de vie de la commission + contexte d'apprentissage
alter table public.suggestion_attributions
  add column if not exists statut text not null default 'en_attente',
  add column if not exists produit_declencheur_id uuid references public.produits(id) on delete set null,
  add column if not exists type_suggestion text not null default 'article',
  add column if not exists combo_groupe uuid,
  add column if not exists montant_vente_cfa int not null default 0,
  add column if not exists remise_cfa int not null default 0,
  add column if not exists heure int,
  add column if not exists dow int,
  add column if not exists credite_le timestamptz,
  add column if not exists annule_le timestamptz,
  add column if not exists motif_annulation text;

do $$ begin
  alter table public.suggestion_attributions
    add constraint suggestion_attributions_statut_chk
    check (statut in ('en_attente','creditee','annulee'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.suggestion_attributions
    add constraint suggestion_attributions_type_chk
    check (type_suggestion in ('article','combo'));
exception when duplicate_object then null; end $$;

update public.suggestion_attributions
   set statut = 'creditee'
 where commission_creditee and statut = 'en_attente';

create index if not exists idx_sug_attr_resto_cree
  on public.suggestion_attributions(restaurant_id, cree_le desc);
create index if not exists idx_sug_attr_attente
  on public.suggestion_attributions(suggere_par_id) where statut = 'en_attente';

-- Événements : contexte (déclencheur, commande/panier, combo)
alter table public.suggestion_evenements
  add column if not exists produit_declencheur_id uuid references public.produits(id) on delete set null,
  add column if not exists commande_id uuid,  -- id du panier (= futur id commande), sans FK
  add column if not exists est_combo bool not null default false;

alter table public.suggestion_evenements
  drop constraint if exists suggestion_evenements_type_check;
do $$ begin
  alter table public.suggestion_evenements
    add constraint suggestion_evenements_type_check
    check (type in ('affiche','refuse','accepte','controle'));
exception when duplicate_object then null; end $$;

create index if not exists idx_sug_evt_commande
  on public.suggestion_evenements(commande_id) where commande_id is not null;
create index if not exists idx_sug_evt_contexte
  on public.suggestion_evenements(restaurant_id, produit_id, produit_declencheur_id, created_at desc);

-- wallet_transactions : type 'extourne'
alter table public.wallet_transactions drop constraint if exists wallet_transactions_type_check;
do $$ begin
  alter table public.wallet_transactions
    add constraint wallet_transactions_type_check
    check (type in ('commission','retrait','ajustement','extourne'));
exception when duplicate_object then null; end $$;

-- ============================================================================
-- 2. HELPERS
-- ============================================================================

-- Paramètres effectifs (valeurs par défaut si aucune ligne)
create or replace function public.sugg_parametres(p_restaurant uuid)
returns public.suggestion_parametres
language sql stable security definer set search_path = public
as $fn$
  select coalesce(
    (select sp from public.suggestion_parametres sp where sp.restaurant_id = p_restaurant),
    row(p_restaurant, 2000, 10, 5, 0, 100, 65, true, now())::public.suggestion_parametres
  );
$fn$;

-- Famille commerciale d'un article : boisson / accompagnement / plat / dessert / snack / autre
create or replace function public.sugg_famille(p_activite text, p_poste text, p_nom text, p_prix numeric)
returns text
language sql immutable
as $fn$
  select case
    when lower(p_activite) similar to '%(bar|biere|bière|boisson|cocktail|jus)%'
      or lower(p_nom) similar to '%(coca|jus|voltic|verna|malta|biere|bière|pils|castel|beaufort|guiness|guinness|cocktail|vin |soda|djama|lager|doppel|racine|sport actif|xxl|chill|awoyo|awooyo|desperados|lemon|canette|eau |bissap|gingembre|champizo)%'
      then 'boisson'
    when lower(p_activite) similar to '%(glace|glacier|dessert)%'
      or lower(p_nom) similar to '%(glace|dessert|yaourt|degue|dégué)%'
      then 'dessert'
    when coalesce(p_poste, 'aucun') in ('cuisine','grill')
      and lower(p_nom) similar to '%(frite|alloco|salade|omelette|atieke|attiéké|riz|plantain|miondo|baton|bâton|akume|fufu|brochette|saucisse|ails|aile)%'
      and coalesce(p_prix, 0) <= 1500
      then 'accompagnement'
    when coalesce(p_poste, 'aucun') in ('cuisine','grill') and coalesce(p_prix, 0) >= 1500
      then 'plat'
    when coalesce(p_poste, 'aucun') in ('cuisine','grill')
      then 'snack'
    else 'autre'
  end;
$fn$;

-- Un plat qui contient déjà son accompagnement (ex. « FRITE POULET », « RIZ GRAS VIANDE »)
create or replace function public.sugg_plat_complet(p_nom text)
returns bool
language sql immutable
as $fn$
  select lower(p_nom) similar to '%(frite|alloco|riz|atieke|attiéké|akpan|spaghetti|salade|pizza|burger|shawarma|chawarma|shwarma|djinkoum|pinon|fufu|akume)%';
$fn$;

-- Tranche horaire : 0 matin (<11h) | 1 midi (11-14h) | 2 après-midi (15-17h) | 3 soir (18-21h) | 4 nuit
create or replace function public.sugg_tranche(p_heure int)
returns int
language sql immutable
as $fn$
  select case when p_heure < 11 then 0 when p_heure < 15 then 1
              when p_heure < 18 then 2 when p_heure < 22 then 3 else 4 end;
$fn$;

-- Week-end « commercial » : vendredi soir, samedi, dimanche
create or replace function public.sugg_weekend(p_dow int, p_heure int)
returns bool
language sql immutable
as $fn$
  select p_dow in (0, 6) or (p_dow = 5 and p_heure >= 18);
$fn$;

-- Coût unitaire : prix_achat si renseigné (> 0), sinon estimation prudente
create or replace function public.sugg_cout(p_prix numeric, p_prix_achat int, p_taux_defaut int)
returns numeric
language sql immutable
as $fn$
  select case when coalesce(p_prix_achat, 0) > 0 then p_prix_achat::numeric
              else round(coalesce(p_prix, 0) * p_taux_defaut / 100.0) end;
$fn$;

-- Boost actif (somme si plusieurs) pour un produit
create or replace function public.sugg_boost(p_restaurant uuid, p_produit uuid)
returns table (bonus_percent numeric, bonus_cfa int, priorite numeric, motif text)
language sql stable security definer set search_path = public
as $fn$
  select coalesce(sum(b.commission_bonus_percent), 0)::numeric,
         coalesce(sum(b.commission_bonus_cfa), 0)::int,
         coalesce(max(b.priorite_bonus), 0)::numeric,
         (array_agg(b.motif order by b.priorite_bonus desc))[1]
  from public.suggestion_boosts b
  where b.restaurant_id = p_restaurant and b.produit_id = p_produit
    and b.actif and now() between b.debut and b.fin;
$fn$;

-- ============================================================================
-- 3. MOTEUR : suggestion_produits(p_produit_ids, p_commande_id)
--    p_produit_ids : produits du panier, le DERNIER = article qui vient d'être
--                    ajouté (déclencheur).
--    p_commande_id : id du panier (A/B : groupe témoin déterministe).
-- ============================================================================
drop function if exists public.suggestion_produits(jsonb);

create or replace function public.suggestion_produits(
  p_produit_ids jsonb,
  p_commande_id uuid default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $fn$
declare
  v              public.utilisateurs%rowtype;
  prm            public.suggestion_parametres;
  v_ids          uuid[];
  v_decl         uuid;
  v_decl_nom     text;
  v_decl_famille text;
  v_heure        int;
  v_dow          int;
  v_tranche      int;
  v_weekend      bool;
  v_charge_30    int;
  v_moy_30       numeric;
  v_contexte     text;
  v_panier_total numeric;
  v_a_plat       bool;
  v_a_boisson    bool;
  v_a_accomp     bool;
  v_plat_complet bool;
  v_m            numeric;      -- taux d'encaissement moyen du restaurant (prior)
  v_best         jsonb;
  v_combo        jsonb;
  v_regle        jsonb;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);
  if p_produit_ids is null or jsonb_typeof(p_produit_ids) <> 'array'
     or jsonb_array_length(p_produit_ids) = 0 then
    return null;
  end if;
  prm := public.sugg_parametres(v.restaurant_id);

  v_ids  := array(select jsonb_array_elements_text(p_produit_ids)::uuid);
  v_decl := v_ids[array_length(v_ids, 1)];

  -- ── A/B : groupe témoin (aucune suggestion) déterministe par commande ──
  if p_commande_id is not null and prm.ab_controle_percent > 0
     and ((hashtext(p_commande_id::text)::bigint % 100) + 100) % 100 < prm.ab_controle_percent then
    if not exists (select 1 from public.suggestion_evenements e
                   where e.commande_id = p_commande_id and e.type = 'controle') then
      insert into public.suggestion_evenements
        (restaurant_id, employe_id, produit_id, type, heure, dow, commande_id, produit_declencheur_id)
      values (v.restaurant_id, v.id, null, 'controle',
              extract(hour from now() at time zone 'Africa/Douala')::int,
              extract(dow  from now() at time zone 'Africa/Douala')::int,
              p_commande_id, v_decl);
    end if;
    return jsonb_build_object('controle', true);
  end if;

  v_heure   := extract(hour from now() at time zone 'Africa/Douala')::int;
  v_dow     := extract(dow  from now() at time zone 'Africa/Douala')::int;
  v_tranche := public.sugg_tranche(v_heure);
  v_weekend := public.sugg_weekend(v_dow, v_heure);

  -- ── Charge : commandes des 30 dernières min vs moyenne du même créneau ──
  select count(*) into v_charge_30
  from public.commandes c
  where c.restaurant_id = v.restaurant_id and c.created_at > now() - interval '30 minutes';

  select coalesce(avg(n), 0) into v_moy_30
  from (
    select date_trunc('hour', c.created_at) h, count(*) / 2.0 as n
    from public.commandes c
    where c.restaurant_id = v.restaurant_id
      and c.created_at > now() - interval '28 days'
      and c.statut <> 'annulee'
      and public.sugg_tranche(extract(hour from c.created_at at time zone 'Africa/Douala')::int) = v_tranche
      and public.sugg_weekend(extract(dow from c.created_at at time zone 'Africa/Douala')::int,
                              extract(hour from c.created_at at time zone 'Africa/Douala')::int) = v_weekend
    group by 1
  ) x;

  v_contexte := case
    when v_charge_30 >= greatest(5, v_moy_30 * 1.5) then 'pointe'
    when v_tranche in (3, 4) then 'soiree'
    when v_tranche = 1 and not v_weekend then 'midi_semaine'
    when v_charge_30 <= v_moy_30 * 0.5 then 'calme'
    else 'normal'
  end;

  -- ── Composition du panier ────────────────────────────────────────────
  select coalesce(sum(p.prix_vente_cfa), 0),
         bool_or(f.fam = 'plat'),
         bool_or(f.fam = 'boisson'),
         bool_or(f.fam in ('accompagnement','snack')),
         bool_or(f.fam = 'plat' and public.sugg_plat_complet(p.nom))
    into v_panier_total, v_a_plat, v_a_boisson, v_a_accomp, v_plat_complet
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  cross join lateral (select public.sugg_famille(a.nom, a.poste_preparation, p.nom, p.prix_vente_cfa) fam) f
  where p.id = any(v_ids);

  select p.nom, public.sugg_famille(a.nom, a.poste_preparation, p.nom, p.prix_vente_cfa)
    into v_decl_nom, v_decl_famille
  from public.produits p join public.me_activites a on a.id = p.activite_id
  where p.id = v_decl;

  -- Prior : taux moyen « encaissé / affiché » du restaurant (60 j), lissé
  select (coalesce((select count(*) from public.suggestion_attributions sa
                    where sa.restaurant_id = v.restaurant_id and sa.statut = 'creditee'
                      and sa.cree_le > now() - interval '60 days'), 0) + 1.0)
       / (coalesce((select count(*) from public.suggestion_evenements e
                    where e.restaurant_id = v.restaurant_id and e.type = 'affiche'
                      and e.created_at > now() - interval '60 days'), 0) + 5.0)
    into v_m;
  v_m := least(greatest(v_m, 0.05), 0.95);

  -- Table de travail : candidats scorés
  create temporary table if not exists tmp_sugg_cand (
    id uuid primary key, nom text, prix int, activite_id uuid, activite_nom text,
    image_url text, famille text, poste text, suivi_stock bool, stock int,
    cout numeric, marge numeric, has_regle bool,
    co numeric, slot numeric, p_pair numeric, nb_aff_pair int, nb_enc_pair int,
    refus_ctx int, boost_prio numeric, boost_pct numeric, boost_cfa int, boost_motif text,
    facteur_ctx numeric, score numeric, raison text
  ) on commit drop;
  truncate tmp_sugg_cand;

  insert into tmp_sugg_cand (id, nom, prix, activite_id, activite_nom, image_url, famille,
                             poste, suivi_stock, stock, cout, marge, has_regle)
  select p.id, p.nom, round(p.prix_vente_cfa)::int, a.id, a.nom, p.image_url,
         public.sugg_famille(a.nom, a.poste_preparation, p.nom, p.prix_vente_cfa),
         a.poste_preparation, coalesce(p.suivi_stock, false), coalesce(p.stock_actuel, 0),
         public.sugg_cout(p.prix_vente_cfa, p.prix_achat, prm.taux_cout_defaut_percent),
         p.prix_vente_cfa - public.sugg_cout(p.prix_vente_cfa, p.prix_achat, prm.taux_cout_defaut_percent),
         exists (select 1 from public.suggestion_regles r
                 where r.restaurant_id = v.restaurant_id and r.actif and r.produit_suggere_id = p.id)
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where a.restaurant_id = v.restaurant_id
    and coalesce(p.en_vente, true)
    and not coalesce(p.archive, false)
    and coalesce(a.visible_service, true)
    and p.prix_vente_cfa > 0
    and p.id <> all(v_ids)
    and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) >= 2);

  -- 1) Co-occurrence (lift simplifié) : déclencheur ×2, reste du panier ×1
  update tmp_sugg_cand t set co = s.co
  from (
    select lc2.produit_id,
           sum(case when lc1.produit_id = v_decl then 2.0 else 1.0 end)
             / sqrt(greatest((select count(*) from public.lignes_commande l3
                              where l3.produit_id = lc2.produit_id), 1)) as co
    from public.lignes_commande lc1
    join public.lignes_commande lc2 on lc2.commande_id = lc1.commande_id
                                    and lc2.produit_id <> lc1.produit_id
    join public.commandes c on c.id = lc1.commande_id
    where lc1.produit_id = any(v_ids)
      and c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
      and c.created_at > now() - interval '90 days'
    group by lc2.produit_id
  ) s where s.produit_id = t.id;

  -- 2) Popularité sur le même créneau (tranche horaire × type de jour), 60 j
  update tmp_sugg_cand t set slot = s.n
  from (
    select lc.produit_id, sum(lc.quantite)::numeric as n
    from public.lignes_commande lc
    join public.commandes c on c.id = lc.commande_id
    where c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
      and c.created_at > now() - interval '60 days'
      and public.sugg_tranche(extract(hour from c.created_at at time zone 'Africa/Douala')::int) = v_tranche
      and public.sugg_weekend(extract(dow from c.created_at at time zone 'Africa/Douala')::int,
                              extract(hour from c.created_at at time zone 'Africa/Douala')::int) = v_weekend
    group by lc.produit_id
  ) s where s.produit_id = t.id;

  -- 3) Conversion RÉELLE (encaissée / affichée), lissage bayésien hiérarchique :
  --    global produit -> créneau (tranche × jour) -> paire (déclencheur -> suggéré)
  update tmp_sugg_cand t set
    p_pair      = x.p_pair,
    nb_aff_pair = x.aff_p,
    nb_enc_pair = x.enc_p
  from (
    select c.id,
           aff_p, enc_p,
           (enc_p + 5 * p_slot) / (aff_p + 5.0) as p_pair
    from tmp_sugg_cand c
    cross join lateral (
      select
        count(*) filter (where e.type = 'affiche')                                       as aff_g,
        count(*) filter (where e.type = 'affiche' and public.sugg_tranche(e.heure) = v_tranche
                           and public.sugg_weekend(e.dow, e.heure) = v_weekend)          as aff_s,
        count(*) filter (where e.type = 'affiche' and e.produit_declencheur_id = v_decl) as aff_p
      from public.suggestion_evenements e
      where e.restaurant_id = v.restaurant_id and e.produit_id = c.id
        and e.created_at > now() - interval '60 days'
    ) ev
    cross join lateral (
      select
        count(*)                                                                          as enc_g,
        count(*) filter (where public.sugg_tranche(sa.heure) = v_tranche
                           and public.sugg_weekend(sa.dow, sa.heure) = v_weekend)         as enc_s,
        count(*) filter (where sa.produit_declencheur_id = v_decl)                        as enc_p
      from public.suggestion_attributions sa
      where sa.restaurant_id = v.restaurant_id and sa.produit_id = c.id
        and sa.statut = 'creditee'
        and sa.cree_le > now() - interval '60 days'
    ) en
    cross join lateral (select (en.enc_g + 5 * v_m) / (ev.aff_g + 5.0) as p_glob) g
    cross join lateral (select (en.enc_s + 5 * g.p_glob) / (ev.aff_s + 5.0) as p_slot) s
  ) x where x.id = t.id;

  -- 4) Refus répétés dans le même contexte (même déclencheur OU même tranche),
  --    14 j, postérieurs à la dernière acceptation dans ce contexte
  update tmp_sugg_cand t set refus_ctx = r.n
  from (
    select e.produit_id, count(*)::int as n
    from public.suggestion_evenements e
    where e.restaurant_id = v.restaurant_id and e.type = 'refuse'
      and e.created_at > now() - interval '14 days'
      and (e.produit_declencheur_id = v_decl or public.sugg_tranche(e.heure) = v_tranche)
      and e.created_at > coalesce((
            select max(sa.cree_le) from public.suggestion_attributions sa
            where sa.restaurant_id = v.restaurant_id and sa.produit_id = e.produit_id
              and sa.statut <> 'annulee'
              and (sa.produit_declencheur_id = v_decl or public.sugg_tranche(sa.heure) = v_tranche)
          ), '-infinity'::timestamptz)
    group by e.produit_id
  ) r where r.produit_id = t.id;

  -- 5) Boosts manager
  update tmp_sugg_cand t set
    boost_prio = b.priorite, boost_pct = b.bonus_percent, boost_cfa = b.bonus_cfa, boost_motif = b.motif
  from (select c.id, bb.* from tmp_sugg_cand c cross join lateral public.sugg_boost(v.restaurant_id, c.id) bb) b
  where b.id = t.id;

  -- 6) Facteur de contexte (pointe / soirée / midi) + complémentarité du panier
  update tmp_sugg_cand t set facteur_ctx =
      (case v_contexte
         when 'pointe'       then case when t.famille in ('boisson','accompagnement','snack','dessert') or t.poste = 'aucun' then 1.35
                                       when t.famille = 'plat' then 0.55 else 1.0 end
         when 'soiree'       then case when t.famille = 'plat' and (t.prix >= 4000
                                         or lower(t.nom) similar to '%(entier|pizza|compose|six|gros|partage)%') then 1.30
                                       when t.famille = 'boisson' then 1.10 else 1.0 end
         when 'midi_semaine' then case when t.famille in ('boisson','accompagnement') then 1.20
                                       when t.famille = 'plat' and t.prix >= 5000 then 0.75 else 1.0 end
         when 'calme'        then case when t.famille in ('plat','dessert') then 1.15 else 1.0 end
         else 1.0 end)
    * (case
         when v_a_plat and not v_a_boisson and t.famille = 'boisson' then 1.45
         when v_a_plat and not v_a_accomp and not v_plat_complet and t.famille = 'accompagnement' then 1.35
         when v_a_plat and t.famille = 'plat' and v_contexte <> 'soiree' then 0.55
         when not v_a_plat and v_a_boisson and t.famille in ('snack','accompagnement') then 1.30
         when t.famille = 'autre' then 0.50
         else 1.0 end)
    -- pas de substitution : bière après bière, frites après frites...
    * (case
         when t.famille = v_decl_famille and t.famille in ('boisson','accompagnement','dessert') then 0.35
         when t.famille = v_decl_famille and t.famille = 'plat' and v_contexte <> 'soiree' then 0.60
         else 1.0 end);

  -- 7) Score final
  with mx as (
    select greatest(max(co), 0.0001) mco, greatest(max(slot), 0.0001) mslot,
           greatest(max(marge), 1) mmarge
    from tmp_sugg_cand
  )
  update tmp_sugg_cand t set score =
    (  30 * coalesce(t.co, 0)   / mx.mco
     + 20 * coalesce(t.slot, 0) / mx.mslot
     + 15 * greatest(t.marge, 0) / mx.mmarge
     + 10 * case when v_panier_total <= 0 then 0.5
                 when t.prix between v_panier_total * 0.15 and v_panier_total * 0.60 then 1.0
                 when t.prix < v_panier_total * 0.15 then t.prix / greatest(v_panier_total * 0.15, 1)
                 else (v_panier_total * 0.60) / greatest(t.prix, 1) end
     + 10 * case when t.suivi_stock and t.stock > 30 then 1.0 when t.suivi_stock and t.stock > 10 then 0.6 else 0.4 end
     + 15 * case when t.has_regle or coalesce(t.boost_prio, 0) > 0 then 1.0 else 0 end
    )
    -- apprentissage : lift du taux d'encaissement réel vs moyenne du restaurant (borné)
    * least(greatest(0.5 + 0.5 * coalesce(t.p_pair, v_m) / v_m, 0.4), 2.0)
    -- pénalité douce sur refus répétés (rotation)
    * power(0.65, coalesce(t.refus_ctx, 0))
    * coalesce(t.facteur_ctx, 1.0)
    * (1 + coalesce(t.boost_prio, 0))
  from mx;

  -- Rotation automatique : ≥ 4 refus consécutifs dans ce contexte -> exclu
  delete from tmp_sugg_cand where coalesce(refus_ctx, 0) >= 4;

  -- ── Combiné intelligent : plat sans boisson et/ou sans accompagnement ──
  if prm.combos_actifs and coalesce(v_a_plat, false)
     and (not coalesce(v_a_boisson, false)
          or (not coalesce(v_a_accomp, false) and not coalesce(v_plat_complet, false))) then
    with
    boisson as (
      select * from tmp_sugg_cand
      where famille = 'boisson' and not coalesce(v_a_boisson, false)
      order by score desc nulls last limit 1
    ),
    accomp as (
      select * from tmp_sugg_cand
      where famille = 'accompagnement'
        and not coalesce(v_a_accomp, false) and not coalesce(v_plat_complet, false)
      order by score desc nulls last limit 1
    ),
    items as (select * from accomp union all select * from boisson),
    agg as (
      select count(*) n,
             sum(prix) prix_total,
             sum(marge) marge_brute,
             0 remise,  -- aucune remise client
             sum(coalesce(boost_cfa, 0)) boost_cfa,
             max(coalesce(boost_pct, 0)) boost_pct,
             jsonb_agg(jsonb_build_object(
               'produit_id', id::text, 'nom', nom, 'prix', prix, 'famille', famille,
               'activite_id', activite_id::text, 'activite_nom', activite_nom,
               'image_url', image_url, 'stock', case when suivi_stock then stock end
             ) order by case famille when 'accompagnement' then 0 else 1 end) items,
             avg(coalesce(p_pair, v_m)) p_conv
      from items
    ),
    calc as (
      select a.*,
             round((a.prix_total - a.remise) * (prm.combo_commission_percent + a.boost_pct) / 100.0)::int
               + a.boost_cfa as commission_brute
      from agg a
    )
    select case
      when c.n >= 1 and (c.marge_brute - c.remise - prm.marge_min_cfa) > 0 then
        jsonb_build_object(
          'items',           c.items,
          'type',            case when c.n >= 2 then 'repas_complet' else 'duo' end,
          'prix_total',      c.prix_total,
          'remise_cfa',      c.remise,
          'prix_combo',      c.prix_total - c.remise,
          -- commission plafonnée pour garder marge nette ≥ marge minimale
          'commission_cfa',  greatest(0, least(c.commission_brute,
                                 floor(c.marge_brute - c.remise - prm.marge_min_cfa)::int)),
          'marge_nette_cfa', floor(c.marge_brute - c.remise
                                   - greatest(0, least(c.commission_brute,
                                       floor(c.marge_brute - c.remise - prm.marge_min_cfa)::int)))::int,
          'taux_conversion_percent', round(c.p_conv * 100)::int
        )
      end
    into v_combo
    from calc c;
  end if;

  -- ── Règle manager applicable (non saturée de refus) ─────────────────
  select jsonb_build_object(
           'id', t.id, 'regle_id', r.id::text, 'libelle', nullif(r.libelle, ''),
           'commission_cfa',
             greatest(0, least(
               (case when r.commission_montant_cfa > 0 then r.commission_montant_cfa
                     else round(t.prix * r.commission_percent / 100.0)::int end)
               + round(t.prix * coalesce(t.boost_pct, 0) / 100.0)::int + coalesce(t.boost_cfa, 0),
               floor(t.marge - prm.marge_min_cfa)::int)),
           'commission_percent', r.commission_percent)
    into v_regle
  from public.suggestion_regles r
  join tmp_sugg_cand t on t.id = r.produit_suggere_id
  where r.restaurant_id = v.restaurant_id and r.actif
    and (r.produit_declencheur_id = any(v_ids)
         or r.activite_declencheur_id in (select p2.activite_id from public.produits p2 where p2.id = any(v_ids)))
  order by r.priorite desc,
           (r.produit_declencheur_id = v_decl) desc nulls last,
           t.score desc nulls last
  limit 1;

  -- ── Article principal : combo > règle > meilleur score ───────────────
  select jsonb_build_object(
    'produit', jsonb_build_object(
      'id', t.id::text, 'nom', t.nom, 'prix', t.prix,
      'activite_id', t.activite_id::text, 'activite_nom', t.activite_nom,
      'image_url', t.image_url),
    'famille', t.famille,
    'raison_label', coalesce(
      case when v_combo is null and v_regle is not null and (v_regle->>'id')::uuid = t.id
           then v_regle->>'libelle' end,
      case
        when v_combo is not null then
          case when v_combo->>'type' = 'repas_complet' then 'Menu complet suggéré' else 'Duo gagnant' end
        when t.boost_motif = 'nouveau' then 'Nouveauté à faire découvrir'
        when t.boost_motif = 'destockage' then 'Offre du moment'
        when coalesce(t.nb_enc_pair, 0) >= 3 then 'Les clients disent souvent oui'
        when v_contexte = 'pointe' and t.famille in ('boisson','accompagnement','snack') then 'Rapide à servir • heure de pointe'
        when v_contexte = 'soiree' and t.famille = 'plat' and t.prix >= 4000 then 'Idéal à partager ce soir'
        when v_contexte = 'soiree' and t.famille = 'plat' then 'Parfait pour ce soir'
        when coalesce(t.co, 0) > 0 then 'Souvent commandé ensemble'
        when coalesce(t.slot, 0) > 0 then 'Populaire à cette heure'
        else 'Complément idéal'
      end),
    'source', case when v_combo is not null then 'combo'
                   when v_regle is not null and (v_regle->>'id')::uuid = t.id then 'regle'
                   else 'intelligent' end,
    'regle_id', case when v_regle is not null and (v_regle->>'id')::uuid = t.id then v_regle->>'regle_id' end,
    'commission_percent', case when v_regle is not null and (v_regle->>'id')::uuid = t.id
                               then (v_regle->>'commission_percent')::numeric
                               when v_combo is not null then prm.combo_commission_percent
                               else prm.commission_defaut_percent + coalesce(t.boost_pct, 0) end,
    'commission_montant_cfa', case
        when v_combo is not null then (v_combo->>'commission_cfa')::int
        when v_regle is not null and (v_regle->>'id')::uuid = t.id then (v_regle->>'commission_cfa')::int
        else greatest(0, least(
               round(t.prix * (prm.commission_defaut_percent + coalesce(t.boost_pct, 0)) / 100.0)::int
                 + coalesce(t.boost_cfa, 0),
               floor(t.marge - prm.marge_min_cfa)::int)) end,
    'declencheur_id', v_decl::text,
    'declencheur_nom', v_decl_nom,
    'declencheur_famille', v_decl_famille,
    'contexte', v_contexte,
    'taux_conversion_percent', round(coalesce(t.p_pair, v_m) * 100)::int,
    'boost_motif', t.boost_motif,
    'combo', v_combo,
    -- compatibilité ascendante (≤ 078) : 2e article du combo
    'combo_item', case when v_combo is not null and jsonb_array_length(v_combo->'items') >= 2 then
                    jsonb_build_object('produit_id', v_combo->'items'->1->>'produit_id',
                                       'nom', v_combo->'items'->1->>'nom',
                                       'prix', (v_combo->'items'->1->>'prix')::int) end
  )
  into v_best
  from tmp_sugg_cand t
  where (v_combo is not null and t.id = (v_combo->'items'->0->>'produit_id')::uuid)
     or (v_combo is null and v_regle is not null and t.id = (v_regle->>'id')::uuid)
     or (v_combo is null and v_regle is null)
  order by t.score desc nulls last, t.marge desc
  limit 1;

  return v_best;
end;
$fn$;

revoke execute on function public.suggestion_produits(jsonb, uuid) from public, anon;
grant  execute on function public.suggestion_produits(jsonb, uuid) to authenticated;

-- ============================================================================
-- 4. ÉVÉNEMENTS (affiche / refuse / accepte)
-- ============================================================================
drop function if exists public.enregistrer_evenement_suggestion(text, uuid, uuid);

create or replace function public.enregistrer_evenement_suggestion(
  p_type           text,
  p_produit_id     uuid,
  p_regle_id       uuid    default null,
  p_declencheur_id uuid    default null,
  p_commande_id    uuid    default null,
  p_est_combo      bool    default false
)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);
  if p_type not in ('affiche','refuse','accepte') then
    raise exception 'TYPE_EVENEMENT_INVALIDE';
  end if;
  insert into public.suggestion_evenements
    (restaurant_id, employe_id, produit_id, regle_id, type, heure, dow,
     produit_declencheur_id, commande_id, est_combo)
  values (v.restaurant_id, v.id, p_produit_id, p_regle_id, p_type,
          extract(hour from now() at time zone 'Africa/Douala')::int,
          extract(dow  from now() at time zone 'Africa/Douala')::int,
          p_declencheur_id, p_commande_id, coalesce(p_est_combo, false));
end;
$fn$;
revoke execute on function public.enregistrer_evenement_suggestion(text, uuid, uuid, uuid, uuid, bool) from public, anon;
grant  execute on function public.enregistrer_evenement_suggestion(text, uuid, uuid, uuid, uuid, bool) to authenticated;

-- ============================================================================
-- 5. WALLET SÉCURISÉ
-- ============================================================================

-- Crédite les attributions en attente d'une commande encaissée (idempotent)
create or replace function public.sugg_crediter_commande(p_commande_id uuid)
returns int
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  r record;
  n int := 0;
begin
  for r in
    select sa.id, sa.produit_id, sa.suggere_par_id, sa.restaurant_id, sa.commission_montant_cfa,
           sa.type_suggestion, p.nom
    from public.suggestion_attributions sa
    join public.produits p on p.id = sa.produit_id
    where sa.commande_id = p_commande_id and sa.statut = 'en_attente'
    for update of sa
  loop
    -- l'article doit toujours être sur la commande
    if not exists (select 1 from public.lignes_commande lc
                   where lc.commande_id = p_commande_id and lc.produit_id = r.produit_id) then
      update public.suggestion_attributions
         set statut = 'annulee', annule_le = now(), motif_annulation = 'article_retire'
       where id = r.id;
      continue;
    end if;
    if r.commission_montant_cfa > 0 then
      insert into public.wallet_transactions
        (utilisateur_id, restaurant_id, commande_id, attribution_id, type, montant_cfa, description)
      values (r.suggere_par_id, r.restaurant_id, p_commande_id, r.id, 'commission',
              r.commission_montant_cfa,
              case when r.type_suggestion = 'combo' then 'Commission combo — ' else 'Commission — ' end || r.nom);
    end if;
    update public.suggestion_attributions
       set statut = 'creditee', commission_creditee = true, credite_le = now()
     where id = r.id;
    n := n + 1;
  end loop;
  return n;
end;
$fn$;
revoke execute on function public.sugg_crediter_commande(uuid) from public, anon, authenticated;

-- Annule les attributions (et extourne si déjà créditées)
create or replace function public.sugg_annuler_attributions(p_commande_id uuid, p_produit_id uuid, p_motif text)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  r record;
begin
  for r in
    select sa.id, sa.statut, sa.suggere_par_id, sa.restaurant_id, sa.commission_montant_cfa
    from public.suggestion_attributions sa
    where sa.commande_id = p_commande_id
      and (p_produit_id is null or sa.produit_id = p_produit_id)
      and sa.statut <> 'annulee'
    for update
  loop
    if r.statut = 'creditee' and r.commission_montant_cfa > 0 then
      insert into public.wallet_transactions
        (utilisateur_id, restaurant_id, commande_id, attribution_id, type, montant_cfa, description)
      values (r.suggere_par_id, r.restaurant_id, p_commande_id, r.id, 'extourne',
              -r.commission_montant_cfa, 'Extourne — ' || p_motif);
    end if;
    update public.suggestion_attributions
       set statut = 'annulee', commission_creditee = false, annule_le = now(), motif_annulation = p_motif
     where id = r.id;
  end loop;
end;
$fn$;
revoke execute on function public.sugg_annuler_attributions(uuid, uuid, text) from public, anon, authenticated;

-- Trigger commandes : encaissement -> crédit ; annulation -> annulation/extourne
create or replace function public.trg_sugg_commande_statut()
returns trigger
language plpgsql security definer set search_path = public
as $fn$
begin
  if new.statut = 'annulee' and old.statut is distinct from 'annulee' then
    perform public.sugg_annuler_attributions(new.id, null, 'commande_annulee');
  elsif new.statut <> 'annulee'
        and (new.statut = 'payee' or new.encaisse_le is not null)
        and not (old.statut = 'payee' or old.encaisse_le is not null) then
    perform public.sugg_crediter_commande(new.id);
  end if;
  return new;
exception when others then
  -- ne jamais bloquer un encaissement / une annulation à cause des commissions
  raise warning 'trg_sugg_commande_statut %: %', new.id, sqlerrm;
  return new;
end;
$fn$;

drop trigger if exists trg_sugg_commande_statut on public.commandes;
create trigger trg_sugg_commande_statut
  after update of statut, encaisse_le on public.commandes
  for each row execute function public.trg_sugg_commande_statut();

-- Trigger lignes : article suggéré retiré avant paiement -> commission annulée
create or replace function public.trg_sugg_ligne_supprimee()
returns trigger
language plpgsql security definer set search_path = public
as $fn$
begin
  if not exists (select 1 from public.lignes_commande lc
                 where lc.commande_id = old.commande_id and lc.produit_id = old.produit_id) then
    perform public.sugg_annuler_attributions(old.commande_id, old.produit_id, 'article_retire');
  end if;
  return old;
exception when others then
  raise warning 'trg_sugg_ligne_supprimee %: %', old.commande_id, sqlerrm;
  return old;
end;
$fn$;

drop trigger if exists trg_sugg_ligne_supprimee on public.lignes_commande;
create trigger trg_sugg_ligne_supprimee
  after delete on public.lignes_commande
  for each row execute function public.trg_sugg_ligne_supprimee();

-- ============================================================================
-- 6. ENREGISTREMENT DES SUGGESTIONS ACCEPTÉES (montants calculés serveur)
--    p_items : [{produit_id, regle_id?, declencheur_id?, combo_groupe?}]
--    Les items d'un même combo_groupe forment un combiné (commission combo).
--    Aucune remise client : les prix des lignes ne sont jamais modifiés.
-- ============================================================================
create or replace function public.enregistrer_suggestions_commande(
  p_commande_id uuid,
  p_items       jsonb
)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  prm      public.suggestion_parametres;
  c        public.commandes%rowtype;
  g        record;
  v_heure  int := extract(hour from now() at time zone 'Africa/Douala')::int;
  v_dow    int := extract(dow  from now() at time zone 'Africa/Douala')::int;
  v_comm   int;
  v_remise int;
  v_total_remise int := 0;
  v_nb     int := 0;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);
  prm := public.sugg_parametres(v.restaurant_id);

  select * into c from public.commandes
   where id = p_commande_id and cree_par_id = v.id and restaurant_id = v.restaurant_id
   for update;
  if not found then raise exception 'COMMANDE_INVALIDE'; end if;
  if c.statut = 'annulee' then return jsonb_build_object('nb', 0); end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then return jsonb_build_object('nb', 0); end if;

  create temporary table if not exists tmp_sugg_items (
    produit_id uuid primary key, regle_id uuid, declencheur_id uuid, combo_groupe uuid,
    prix numeric, quantite int, marge_unit numeric, montant numeric
  ) on commit drop;
  truncate tmp_sugg_items;

  insert into tmp_sugg_items (produit_id, regle_id, declencheur_id, combo_groupe, prix, quantite, marge_unit, montant)
  select distinct on (x.produit_id)
         x.produit_id, x.regle_id, x.declencheur_id, x.combo_groupe,
         lc.prix_unitaire_cfa, lc.quantite,
         lc.prix_unitaire_cfa - public.sugg_cout(p.prix_vente_cfa, p.prix_achat, prm.taux_cout_defaut_percent),
         lc.prix_unitaire_cfa * lc.quantite
  from jsonb_to_recordset(p_items) as x(produit_id uuid, regle_id uuid, declencheur_id uuid, combo_groupe uuid)
  join public.lignes_commande lc on lc.commande_id = p_commande_id and lc.produit_id = x.produit_id
  join public.produits p on p.id = x.produit_id
  where x.produit_id is not null;

  -- ── Combos : commission dédiée, prix des lignes inchangés ──
  for g in
    select t.combo_groupe, count(*) n, sum(t.prix) prix_total, sum(t.marge_unit) marge
    from tmp_sugg_items t where t.combo_groupe is not null
    group by t.combo_groupe
  loop
    v_remise := 0;  -- aucune remise client
    -- commission combo (+ boosts) plafonnée par la marge nette
    select round((g.prix_total - v_remise) * (prm.combo_commission_percent
                 + coalesce(max(b.bonus_percent), 0)) / 100.0)::int + coalesce(sum(b.bonus_cfa), 0)
      into v_comm
    from tmp_sugg_items t
    cross join lateral public.sugg_boost(v.restaurant_id, t.produit_id) b
    where t.combo_groupe = g.combo_groupe;
    v_comm := greatest(0, least(coalesce(v_comm, 0), floor(g.marge - v_remise - prm.marge_min_cfa)::int));

    insert into public.suggestion_attributions
      (commande_id, produit_id, regle_id, suggere_par_id, restaurant_id,
       commission_percent, commission_montant_cfa, produit_declencheur_id, type_suggestion,
       combo_groupe, montant_vente_cfa, remise_cfa, heure, dow)
    select p_commande_id, t.produit_id, t.regle_id, v.id, v.restaurant_id,
           prm.combo_commission_percent,
           -- commission répartie au prorata (arrondi sur le 1er article)
           case when row_number() over (order by t.prix desc) = 1
                then v_comm - (sum(round(v_comm * t.prix / g.prix_total)) over () - round(v_comm * t.prix / g.prix_total))::int
                else round(v_comm * t.prix / g.prix_total)::int end,
           t.declencheur_id, 'combo', g.combo_groupe,
           round(t.montant - v_remise * t.prix / g.prix_total)::int,
           round(v_remise * t.prix / g.prix_total)::int,
           v_heure, v_dow
    from tmp_sugg_items t
    where t.combo_groupe = g.combo_groupe
    on conflict (commande_id, produit_id, suggere_par_id) do nothing;
    v_nb := v_nb + g.n;
  end loop;

  -- ── Articles seuls ──────────────────────────────────────────────────
  insert into public.suggestion_attributions
    (commande_id, produit_id, regle_id, suggere_par_id, restaurant_id,
     commission_percent, commission_montant_cfa, produit_declencheur_id, type_suggestion,
     montant_vente_cfa, heure, dow)
  select p_commande_id, t.produit_id, r.id, v.id, v.restaurant_id,
         coalesce(r.commission_percent, prm.commission_defaut_percent),
         greatest(0, least(
           coalesce(case when r.commission_montant_cfa > 0 then r.commission_montant_cfa end,
                    round(t.montant * coalesce(r.commission_percent, prm.commission_defaut_percent) / 100.0)::int)
           + round(t.montant * coalesce(b.bonus_percent, 0) / 100.0)::int + coalesce(b.bonus_cfa, 0),
           floor(t.marge_unit * t.quantite - prm.marge_min_cfa)::int)),
         t.declencheur_id, 'article', round(t.montant)::int, v_heure, v_dow
  from tmp_sugg_items t
  left join public.suggestion_regles r
         on r.id = t.regle_id and r.restaurant_id = v.restaurant_id and r.actif
        and r.produit_suggere_id = t.produit_id
  cross join lateral public.sugg_boost(v.restaurant_id, t.produit_id) b
  where t.combo_groupe is null
  on conflict (commande_id, produit_id, suggere_par_id) do nothing;
  get diagnostics v_comm = row_count;
  v_nb := v_nb + v_comm;

  -- Vente directe déjà encaissée : crédit immédiat
  if c.statut = 'payee' or c.encaisse_le is not null then
    perform public.sugg_crediter_commande(p_commande_id);
  end if;

  return jsonb_build_object('nb', v_nb, 'remise_cfa', v_total_remise);
end;
$fn$;
revoke execute on function public.enregistrer_suggestions_commande(uuid, jsonb) from public, anon;
grant  execute on function public.enregistrer_suggestions_commande(uuid, jsonb) to authenticated;

-- Compatibilité : ancienne RPC -> délègue (les montants du client sont IGNORÉS)
create or replace function public.enregistrer_suggestion(
  p_commande_id uuid, p_produit_id uuid, p_regle_id uuid,
  p_commission_percent numeric, p_commission_montant_cfa int)
returns void
language plpgsql security definer set search_path = public
as $fn$
begin
  perform public.enregistrer_suggestions_commande(
    p_commande_id,
    jsonb_build_array(jsonb_build_object('produit_id', p_produit_id, 'regle_id', p_regle_id)));
end;
$fn$;

-- Compatibilité : crédit manuel (idempotent, uniquement si encaissée)
create or replace function public.crediter_commissions(p_commande_id uuid)
returns void
language plpgsql security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);
  if exists (select 1 from public.commandes c
             where c.id = p_commande_id and c.restaurant_id = v.restaurant_id
               and c.statut <> 'annulee' and (c.statut = 'payee' or c.encaisse_le is not null)) then
    perform public.sugg_crediter_commande(p_commande_id);
  end if;
end;
$fn$;

-- Wallet du jour : crédité, en attente, objectif, ventes restantes
create or replace function public.mon_wallet()
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  prm      public.suggestion_parametres;
  v_debut  timestamptz := (date_trunc('day', now() at time zone 'Africa/Douala')) at time zone 'Africa/Douala';
  v_jour   int;
  v_nb_j   int;
  v_att    int;
  v_nb_att int;
  v_moy    int;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);
  prm := public.sugg_parametres(v.restaurant_id);

  select coalesce(sum(wt.montant_cfa), 0)::int,
         (count(*) filter (where wt.type = 'commission') - count(*) filter (where wt.type = 'extourne'))::int
    into v_jour, v_nb_j
  from public.wallet_transactions wt
  where wt.utilisateur_id = v.id and wt.restaurant_id = v.restaurant_id
    and wt.type in ('commission','extourne') and wt.cree_le >= v_debut;

  select coalesce(sum(sa.commission_montant_cfa), 0)::int, count(*)::int
    into v_att, v_nb_att
  from public.suggestion_attributions sa
  where sa.suggere_par_id = v.id and sa.restaurant_id = v.restaurant_id
    and sa.statut = 'en_attente' and sa.commission_montant_cfa > 0
    and sa.cree_le > now() - interval '2 days';

  select coalesce(round(avg(sa.commission_montant_cfa)), 0)::int into v_moy
  from public.suggestion_attributions sa
  where sa.restaurant_id = v.restaurant_id and sa.statut = 'creditee'
    and sa.commission_montant_cfa > 0 and sa.cree_le > now() - interval '30 days';
  if v_moy <= 0 then v_moy := 150; end if;

  return jsonb_build_object(
    'solde', coalesce((select sum(wt.montant_cfa) from public.wallet_transactions wt
                       where wt.utilisateur_id = v.id and wt.restaurant_id = v.restaurant_id), 0)::int,
    'credite_jour_cfa', v_jour,
    'nb_ventes_jour', v_nb_j,
    'en_attente_cfa', v_att,
    'nb_en_attente', v_nb_att,
    'objectif_jour_cfa', prm.objectif_journalier_cfa,
    'commission_moyenne_cfa', v_moy,
    'ventes_restantes', case when prm.objectif_journalier_cfa <= v_jour then 0
                             else ceil((prm.objectif_journalier_cfa - v_jour)::numeric / v_moy)::int end,
    'transactions', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', wt.id::text, 'type', wt.type, 'montant_cfa', wt.montant_cfa,
               'description', wt.description,
               'cree_le', to_char(wt.cree_le at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
               'commande_id', wt.commande_id::text) order by wt.cree_le desc)
      from (select * from public.wallet_transactions
            where utilisateur_id = v.id and restaurant_id = v.restaurant_id
            order by cree_le desc limit 20) wt), '[]'::jsonb)
  );
end;
$fn$;

-- ============================================================================
-- 7. PILOTAGE MANAGER
-- ============================================================================

create or replace function public.lire_parametres_suggestion()
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  p public.suggestion_parametres;
begin
  v := public.exiger_employe(array['manager','admin']);
  p := public.sugg_parametres(v.restaurant_id);
  return to_jsonb(p) - 'restaurant_id';
end;
$fn$;

create or replace function public.enregistrer_parametres_suggestion(p jsonb)
returns void
language plpgsql security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  d public.suggestion_parametres;
begin
  v := public.exiger_employe(array['manager','admin']);
  d := public.sugg_parametres(v.restaurant_id);
  insert into public.suggestion_parametres as sp (
    restaurant_id, objectif_journalier_cfa, ab_controle_percent,
    combo_commission_percent, commission_defaut_percent, marge_min_cfa,
    taux_cout_defaut_percent, combos_actifs, modifie_le)
  values (
    v.restaurant_id,
    coalesce((p->>'objectif_journalier_cfa')::int,       d.objectif_journalier_cfa),
    coalesce((p->>'ab_controle_percent')::int,           d.ab_controle_percent),
    coalesce((p->>'combo_commission_percent')::numeric,  d.combo_commission_percent),
    coalesce((p->>'commission_defaut_percent')::numeric, d.commission_defaut_percent),
    coalesce((p->>'marge_min_cfa')::int,                 d.marge_min_cfa),
    coalesce((p->>'taux_cout_defaut_percent')::int,      d.taux_cout_defaut_percent),
    coalesce((p->>'combos_actifs')::bool,                d.combos_actifs),
    now())
  on conflict (restaurant_id) do update set
    objectif_journalier_cfa   = excluded.objectif_journalier_cfa,
    ab_controle_percent       = excluded.ab_controle_percent,
    combo_commission_percent  = excluded.combo_commission_percent,
    commission_defaut_percent = excluded.commission_defaut_percent,
    marge_min_cfa             = excluded.marge_min_cfa,
    taux_cout_defaut_percent  = excluded.taux_cout_defaut_percent,
    combos_actifs             = excluded.combos_actifs,
    modifie_le                = now();
end;
$fn$;

create or replace function public.lister_boosts_suggestion()
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager','admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', b.id::text, 'produit_id', b.produit_id::text, 'produit_nom', p.nom,
      'prix', round(p.prix_vente_cfa)::int,
      'marge_cfa', round(p.prix_vente_cfa - public.sugg_cout(p.prix_vente_cfa, p.prix_achat,
                         (public.sugg_parametres(v.restaurant_id)).taux_cout_defaut_percent))::int,
      'stock', case when p.suivi_stock then p.stock_actuel end,
      'motif', b.motif, 'commission_bonus_percent', b.commission_bonus_percent,
      'commission_bonus_cfa', b.commission_bonus_cfa, 'priorite_bonus', b.priorite_bonus,
      'debut', to_char(b.debut at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
      'fin',   to_char(b.fin   at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
      'actif', b.actif and now() < b.fin) order by b.fin desc)
    from public.suggestion_boosts b join public.produits p on p.id = b.produit_id
    where b.restaurant_id = v.restaurant_id and b.actif and b.fin > now() - interval '7 days'
  ), '[]'::jsonb);
end;
$fn$;

create or replace function public.enregistrer_boost_suggestion(
  p_produit_id uuid, p_motif text, p_bonus_percent numeric, p_bonus_cfa int,
  p_duree_heures int, p_priorite_bonus numeric default 0.5)
returns text
language plpgsql security definer set search_path = public
as $fn$
declare
  v    public.utilisateurs%rowtype;
  v_id uuid;
begin
  v := public.exiger_employe(array['manager','admin']);
  if not exists (select 1 from public.produits p join public.me_activites a on a.id = p.activite_id
                 where p.id = p_produit_id and a.restaurant_id = v.restaurant_id) then
    raise exception 'PRODUIT_INTROUVABLE';
  end if;
  insert into public.suggestion_boosts
    (restaurant_id, produit_id, motif, commission_bonus_percent, commission_bonus_cfa,
     priorite_bonus, fin, cree_par_id)
  values (v.restaurant_id, p_produit_id, coalesce(p_motif, 'marge'),
          coalesce(p_bonus_percent, 0), coalesce(p_bonus_cfa, 0),
          coalesce(p_priorite_bonus, 0.5),
          now() + make_interval(hours => greatest(1, least(coalesce(p_duree_heures, 24), 24 * 30))),
          v.id)
  returning id into v_id;
  return v_id::text;
end;
$fn$;

create or replace function public.arreter_boost_suggestion(p_id uuid)
returns void
language plpgsql security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager','admin']);
  update public.suggestion_boosts set actif = false
   where id = p_id and restaurant_id = v.restaurant_id;
  if not found then raise exception 'BOOST_INTROUVABLE'; end if;
end;
$fn$;

-- Tableau de bord « Ventes suggérées »
create or replace function public.tableau_ventes_suggerees(
  p_debut timestamptz default now() - interval '30 days',
  p_fin   timestamptz default now()
)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  r jsonb;
begin
  v := public.exiger_employe(array['manager','admin']);

  with
  ev as (
    select * from public.suggestion_evenements e
    where e.restaurant_id = v.restaurant_id and e.created_at between p_debut and p_fin
  ),
  att as (
    select sa.*, p.nom as produit_nom, pd.nom as declencheur_nom
    from public.suggestion_attributions sa
    join public.produits p on p.id = sa.produit_id
    left join public.produits pd on pd.id = sa.produit_declencheur_id
    where sa.restaurant_id = v.restaurant_id and sa.cree_le between p_debut and p_fin
  ),
  cmd as (
    select c.id, c.total_cfa,
           exists (select 1 from att a where a.commande_id = c.id and a.statut = 'creditee') as avec_sugg,
           exists (select 1 from ev e where e.commande_id = c.id and e.type = 'affiche')     as groupe_test,
           exists (select 1 from ev e where e.commande_id = c.id and e.type = 'controle')    as groupe_controle
    from public.commandes c
    where c.restaurant_id = v.restaurant_id and c.created_at between p_debut and p_fin
      and c.statut = 'payee'
  ),
  k as (
    select
      (select count(*) from ev where type = 'affiche')::int                          as nb_affiches,
      (select count(*) from ev where type = 'affiche' and est_combo)::int            as nb_affiches_combo,
      (select count(*) from ev where type = 'refuse')::int                           as nb_refus,
      (select count(distinct (commande_id, coalesce(combo_groupe, produit_id))) from att)::int as nb_acceptees,
      (select count(distinct (commande_id, coalesce(combo_groupe, produit_id))) from att where statut = 'creditee')::int as nb_encaissees,
      (select count(distinct (commande_id, coalesce(combo_groupe, produit_id))) from att where statut = 'annulee')::int  as nb_annulees,
      (select count(distinct combo_groupe) from att where combo_groupe is not null)::int as nb_combos_acceptes,
      (select count(distinct combo_groupe) from att where combo_groupe is not null and statut = 'creditee')::int as nb_combos_encaisses,
      (select coalesce(sum(montant_vente_cfa), 0) from att where statut = 'creditee')::bigint as ca_additionnel_cfa,
      (select coalesce(sum(remise_cfa), 0) from att where statut = 'creditee')::bigint        as remises_combo_cfa,
      (select coalesce(sum(commission_montant_cfa), 0) from att where statut = 'en_attente')::bigint as commissions_attente_cfa,
      (select coalesce(sum(wt.montant_cfa), 0) from public.wallet_transactions wt
        where wt.restaurant_id = v.restaurant_id and wt.type in ('commission','extourne')
          and wt.cree_le between p_debut and p_fin)::bigint                            as commissions_versees_cfa,
      (select coalesce(round(avg(total_cfa)), 0) from cmd where avec_sugg)::int      as panier_moyen_avec,
      (select coalesce(round(avg(total_cfa)), 0) from cmd where not avec_sugg)::int  as panier_moyen_sans,
      (select count(*) from cmd where avec_sugg)::int                                as nb_cmd_avec,
      (select count(*) from cmd where not avec_sugg)::int                            as nb_cmd_sans,
      (select coalesce(round(avg(total_cfa)), 0) from cmd where groupe_test)::int    as panier_moyen_test,
      (select coalesce(round(avg(total_cfa)), 0) from cmd where groupe_controle)::int as panier_moyen_controle,
      (select count(*) from cmd where groupe_test)::int                              as nb_cmd_test,
      (select count(*) from cmd where groupe_controle)::int                          as nb_cmd_controle,
      (select coalesce(sum(total_cfa), 0) from cmd)::bigint                          as ca_total_cfa
  )
  select jsonb_build_object(
    'periode', jsonb_build_object('debut', p_debut, 'fin', p_fin),
    'kpi', to_jsonb(k) || jsonb_build_object(
      'taux_acceptation_percent', case when k.nb_affiches > 0 then round(k.nb_acceptees * 100.0 / k.nb_affiches, 1) else 0 end,
      'taux_encaissement_percent', case when k.nb_affiches > 0 then round(k.nb_encaissees * 100.0 / k.nb_affiches, 1) else 0 end,
      'part_ca_suggestions_percent', case when k.ca_total_cfa > 0 then round(k.ca_additionnel_cfa * 100.0 / k.ca_total_cfa, 1) else 0 end,
      'uplift_ab_percent', case when k.panier_moyen_controle > 0 and k.nb_cmd_controle >= 5
                                then round((k.panier_moyen_test - k.panier_moyen_controle) * 100.0 / k.panier_moyen_controle, 1) end
    ),
    'par_tranche', coalesce((
      select jsonb_agg(jsonb_build_object('tranche', t, 'affiches', a, 'encaissees', en,
                       'taux_percent', case when a > 0 then round(en * 100.0 / a, 1) else 0 end) order by t)
      from (
        select tr.t,
               (select count(*) from ev where type = 'affiche' and public.sugg_tranche(ev.heure) = tr.t) a,
               (select count(*) from att where statut = 'creditee' and public.sugg_tranche(att.heure) = tr.t) en
        from generate_series(0, 4) tr(t)
      ) s), '[]'::jsonb),
    'top_paires', coalesce((
      select jsonb_agg(x order by (x->>'encaissees')::int desc, (x->>'taux_percent')::numeric desc)
      from (
        select jsonb_build_object(
          'declencheur_nom', coalesce(pd.nom, '—'), 'produit_nom', p.nom,
          'affiches', count(*) filter (where e.type = 'affiche'),
          'refus', count(*) filter (where e.type = 'refuse'),
          'encaissees', (select count(*) from att a2 where a2.produit_id = e.produit_id
                          and a2.produit_declencheur_id is not distinct from e.produit_declencheur_id
                          and a2.statut = 'creditee'),
          'taux_percent', case when count(*) filter (where e.type = 'affiche') > 0
             then round((select count(*) from att a2 where a2.produit_id = e.produit_id
                          and a2.produit_declencheur_id is not distinct from e.produit_declencheur_id
                          and a2.statut = 'creditee') * 100.0
                        / count(*) filter (where e.type = 'affiche'), 1) else 0 end) x
        from ev e
        join public.produits p on p.id = e.produit_id
        left join public.produits pd on pd.id = e.produit_declencheur_id
        where e.type in ('affiche','refuse')
        group by e.produit_id, e.produit_declencheur_id, p.nom, pd.nom
        order by count(*) desc
        limit 15
      ) s), '[]'::jsonb),
    'top_employes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'employe_id', u.id::text, 'employe_nom', trim(coalesce(u.prenom, '') || ' ' || coalesce(u.nom, '')),
        'affiches', (select count(*) from ev where ev.employe_id = u.id and ev.type = 'affiche'),
        'encaissees', s.enc, 'ventes_cfa', s.ventes, 'commissions_cfa', s.comm) order by s.ventes desc)
      from (select suggere_par_id, count(*) filter (where statut = 'creditee') enc,
                   coalesce(sum(montant_vente_cfa) filter (where statut = 'creditee'), 0) ventes,
                   coalesce(sum(commission_montant_cfa) filter (where statut = 'creditee'), 0) comm
            from att group by suggere_par_id) s
      join public.utilisateurs u on u.id = s.suggere_par_id), '[]'::jsonb)
  ) into r
  from k;

  return r;
end;
$fn$;

-- Ancienne RPC (corrigée : colonnes réelles)
create or replace function public.stats_suggestions_manager()
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  t jsonb;
begin
  v := public.exiger_employe(array['manager','admin']);
  t := public.tableau_ventes_suggerees(now() - interval '30 days', now());
  return jsonb_build_object(
    'nb_suggestions',            (t->'kpi'->>'nb_acceptees')::int,
    'total_ventes_cfa',          (t->'kpi'->>'ca_additionnel_cfa')::int,
    'total_commissions_cfa',     (t->'kpi'->>'commissions_versees_cfa')::int + (t->'kpi'->>'commissions_attente_cfa')::int,
    'commissions_creditees_cfa', (t->'kpi'->>'commissions_versees_cfa')::int,
    'nb_affiches',               (t->'kpi'->>'nb_affiches')::int,
    'taux_conversion_percent',   round((t->'kpi'->>'taux_encaissement_percent')::numeric)::int,
    'top_performers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'employe_id', e->>'employe_id', 'employe_nom', e->>'employe_nom',
        'nb_ventes', (e->>'encaissees')::int, 'ventes_cfa', (e->>'ventes_cfa')::int,
        'commissions_cfa', (e->>'commissions_cfa')::int))
      from jsonb_array_elements(t->'top_employes') e), '[]'::jsonb)
  );
end;
$fn$;

-- ============================================================================
-- 8. DROITS
-- ============================================================================
revoke execute on function public.sugg_parametres(uuid) from public, anon;
revoke execute on function public.sugg_boost(uuid, uuid) from public, anon;
revoke execute on function public.lire_parametres_suggestion() from public, anon;
grant  execute on function public.lire_parametres_suggestion() to authenticated;
revoke execute on function public.enregistrer_parametres_suggestion(jsonb) from public, anon;
grant  execute on function public.enregistrer_parametres_suggestion(jsonb) to authenticated;
revoke execute on function public.lister_boosts_suggestion() from public, anon;
grant  execute on function public.lister_boosts_suggestion() to authenticated;
revoke execute on function public.enregistrer_boost_suggestion(uuid, text, numeric, int, int, numeric) from public, anon;
grant  execute on function public.enregistrer_boost_suggestion(uuid, text, numeric, int, int, numeric) to authenticated;
revoke execute on function public.arreter_boost_suggestion(uuid) from public, anon;
grant  execute on function public.arreter_boost_suggestion(uuid) to authenticated;
revoke execute on function public.tableau_ventes_suggerees(timestamptz, timestamptz) from public, anon;
grant  execute on function public.tableau_ventes_suggerees(timestamptz, timestamptz) to authenticated;
revoke execute on function public.trg_sugg_commande_statut() from public, anon, authenticated;
revoke execute on function public.trg_sugg_ligne_supprimee() from public, anon, authenticated;

-- ═════════════════════════════════════════════════════════════════════
-- Top recommandations : taux basé sur les ventes encaissées, repli sur
-- les ventes réelles 30 j × marge tant que l'historique est faible.
-- ═════════════════════════════════════════════════════════════════════
drop function if exists public.top_produits_suggestions(text);

create function public.top_produits_suggestions(p_critere text default 'conversion')
returns table(produit_id uuid, nom text, activite_nom text, prix bigint, image_url text,
              nb_affiches integer, nb_acceptes integer, taux_conversion_percent integer,
              commission_total_cfa bigint, commission_moy_cfa integer, accroche text)
language plpgsql stable security definer set search_path to 'public'
as $function$
declare
  v public.utilisateurs%rowtype;
  prm public.suggestion_parametres;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);
  prm := public.sugg_parametres(v.restaurant_id);

  return query
  with
  affiches as (
    select se.produit_id, count(*)::int as nb
    from public.suggestion_evenements se
    where se.type = 'affiche' and se.restaurant_id = v.restaurant_id
      and se.created_at >= now() - interval '30 days'
    group by se.produit_id
  ),
  acceptes as (
    select sa.produit_id,
           count(*) filter (where sa.statut <> 'annulee')::int as nb,
           count(*) filter (where sa.statut = 'creditee')::int as nb_enc,
           coalesce(sum(sa.commission_montant_cfa) filter (where sa.statut = 'creditee'), 0)::bigint as comm_total
    from public.suggestion_attributions sa
    where sa.restaurant_id = v.restaurant_id and sa.cree_le >= now() - interval '30 days'
    group by sa.produit_id
  ),
  -- Repli tant que l'historique de suggestions est faible : ventes réelles 30 j
  ventes as (
    select lc.produit_id, sum(lc.quantite)::int as qte
    from public.lignes_commande lc
    join public.commandes c on c.id = lc.commande_id
    where c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
      and c.created_at >= now() - interval '30 days'
    group by lc.produit_id
  ),
  accroche_cte as (
    select distinct on (sr.produit_suggere_id) sr.produit_suggere_id, sr.libelle::text as libelle
    from public.suggestion_regles sr
    where sr.restaurant_id = v.restaurant_id and sr.actif and sr.libelle <> ''
    order by sr.produit_suggere_id, sr.priorite desc
  ),
  base as (
    select p.id, p.nom::text nom, act.nom::text act_nom, round(p.prix_vente_cfa)::bigint prix, p.image_url::text img,
           coalesce(aff.nb, 0) n_aff, coalesce(acc.nb_enc, 0) n_enc, coalesce(acc.comm_total, 0) comm,
           coalesce(ve.qte, 0) qte,
           p.prix_vente_cfa - public.sugg_cout(p.prix_vente_cfa, p.prix_achat, prm.taux_cout_defaut_percent) marge,
           public.sugg_famille(act.nom, act.poste_preparation, p.nom, p.prix_vente_cfa) fam,
           acr.libelle
    from public.produits p
    join public.me_activites act on act.id = p.activite_id
    left join affiches aff on aff.produit_id = p.id
    left join acceptes acc on acc.produit_id = p.id
    left join ventes ve on ve.produit_id = p.id
    left join accroche_cte acr on acr.produit_suggere_id = p.id
    where act.restaurant_id = v.restaurant_id
      and coalesce(p.en_vente, true) and not coalesce(p.archive, false)
      and coalesce(act.visible_service, true)
      and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) >= 2)
      and (coalesce(aff.nb, 0) > 0 or coalesce(acc.nb, 0) > 0 or coalesce(ve.qte, 0) > 0)
  )
  select b.id, b.nom, b.act_nom, b.prix, b.img,
         b.n_aff,
         b.n_enc,
         case when b.n_aff > 0 then (b.n_enc * 100 / b.n_aff)::int else 0 end,
         b.comm,
         case when b.n_enc > 0 then (b.comm / b.n_enc)::int else 0 end,
         coalesce(b.libelle, case b.fam
           when 'boisson' then 'À proposer avec chaque plat : « Une boisson bien fraîche avec ça ? »'
           when 'accompagnement' then 'Parfait avec une grillade : « Je vous en mets une portion ? »'
           when 'plat' then 'Plat star du moment, à proposer aux tables qui hésitent'
           when 'dessert' then 'Pour finir le repas : « Une petite douceur ? »'
           else 'Article très demandé en ce moment' end)
  from base b
  order by
    case p_critere
      when 'commission' then b.comm::numeric
      when 'ventes'     then b.n_enc::numeric
      else case when b.n_aff >= 5 then b.n_enc * 100.0 / b.n_aff else 0 end
    end desc nulls last,
    b.qte * greatest(b.marge, 0) desc
  limit 30;
end;
$function$;

revoke execute on function public.top_produits_suggestions(text) from public, anon;
grant  execute on function public.top_produits_suggestions(text) to authenticated;

notify pgrst, 'reload schema';

-- search_path figé sur les helpers (advisor function_search_path_mutable)
alter function public.sugg_cout(numeric,integer,integer) set search_path = public;
alter function public.sugg_famille(text,text,text,numeric) set search_path = public;
alter function public.sugg_plat_complet(text) set search_path = public;
alter function public.sugg_tranche(integer) set search_path = public;
alter function public.sugg_weekend(integer,integer) set search_path = public;

-- ═════════════════════════════════════════════════════════════════════
-- Menus du moment (écran Top serveuse) : pour les plats les plus vendus,
-- le moteur calcule le meilleur combo (stock, marge, commission).
-- ═════════════════════════════════════════════════════════════════════
create or replace function public.menus_du_moment(p_limite int default 6)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v    public.utilisateurs%rowtype;
  r    record;
  s    jsonb;
  res  jsonb := '[]'::jsonb;
  vus  text[] := '{}';
  cle  text;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);
  for r in
    select p.id, p.nom::text nom, round(p.prix_vente_cfa)::int prix, p.image_url::text image_url,
           act.nom::text activite_nom,
           public.sugg_famille(act.nom, act.poste_preparation, p.nom, p.prix_vente_cfa) famille
    from public.produits p
    join public.me_activites act on act.id = p.activite_id
    left join (
      select lc.produit_id, sum(lc.quantite) qte
      from public.lignes_commande lc join public.commandes c on c.id = lc.commande_id
      where c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
        and c.created_at >= now() - interval '30 days'
      group by lc.produit_id) ve on ve.produit_id = p.id
    where act.restaurant_id = v.restaurant_id
      and coalesce(p.en_vente, true) and not coalesce(p.archive, false)
      and coalesce(act.visible_service, true)
      and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) >= 2)
      and public.sugg_famille(act.nom, act.poste_preparation, p.nom, p.prix_vente_cfa) = 'plat'
    order by coalesce(ve.qte, 0) desc, p.prix_vente_cfa desc
    limit 20
  loop
    exit when jsonb_array_length(res) >= greatest(1, least(p_limite, 12));
    begin
      s := public.suggestion_produits(jsonb_build_array(r.id));
    exception when others then
      continue;
    end;
    continue when s is null or s->>'source' is distinct from 'combo' or s->'combo' is null;
    select string_agg(i->>'produit_id', ',' order by i->>'produit_id') into cle
      from jsonb_array_elements(s->'combo'->'items') i;
    continue when cle = any(vus);
    vus := vus || cle;
    res := res || jsonb_build_array(jsonb_build_object(
      'plat', jsonb_build_object('produit_id', r.id::text, 'nom', r.nom, 'prix', r.prix,
                                 'image_url', r.image_url, 'activite_nom', r.activite_nom,
                                 'famille', r.famille),
      'items', s->'combo'->'items',
      'type', s->'combo'->>'type',
      'prix_ajout', (s->'combo'->>'prix_total')::int,
      'prix_menu', r.prix + coalesce((s->'combo'->>'prix_total')::int, 0),
      'commission_cfa', coalesce((s->'combo'->>'commission_cfa')::int, 0),
      'taux_conversion_percent', coalesce((s->'combo'->>'taux_conversion_percent')::int, 0)
    ));
  end loop;
  return res;
end;
$fn$;
revoke execute on function public.menus_du_moment(int) from public, anon;
grant  execute on function public.menus_du_moment(int) to authenticated;

notify pgrst, 'reload schema';

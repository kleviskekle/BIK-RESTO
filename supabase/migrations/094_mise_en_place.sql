-- 094 - Mise en place (shawarmas préparés d'avance, prêts à toaster)
-- ---------------------------------------------------------------------------
-- Des clients trouvent l'attente des shawarmas trop longue. La cuisine prépare
-- donc d'avance un petit lot ; à la commande, il ne reste qu'à toaster.
--
-- Le gérant / l'admin déclarent une « préparation » (par défaut « Shawarma »)
-- et les plats qui en consomment (🌯 SHAWARMA x1, FRITE ALLOCO SHAWARMA x1...).
-- L'écran cuisine affiche en plein écran « Démarrez N shawarmas » quand il
-- faut lancer un lot, décompte les plats vendus depuis, et propose le lot
-- suivant quand il n'en reste presque plus.
--
-- Taille du lot (calcul refait à chaque lecture, heure de Lomé) :
--   attendus = ventes de ces plats sur les [horizon] prochaines minutes :
--              moitié moyenne des 4 derniers mêmes jours de la semaine,
--              moitié moyenne des 14 derniers jours (14 jours seuls s'il y a
--              moins de 2 mêmes jours ouverts) ;
--   rythme   = (vendus aujourd'hui depuis l'ouverture + 2)
--              / (vendus d'habitude à cette heure + 2), borné entre 0,6 et 1,6 ;
--   cible    = arrondi(attendus × rythme × part à préparer %) ;
--   rien si cible < seuil creux (heures calmes : on prépare à la commande) ;
--   sinon lot = cible bornée [lot min, lot max] moins ce qu'il reste déjà,
--   proposé quand il reste au plus [relance] shawarmas prêts.
-- Un shawarma préparé depuis plus de [conservation] minutes est signalé
-- « à retirer ». Valeurs par défaut choisies en rejouant 36 soirs réels de
-- LA CAPITALE (18 nov.-23 déc. 2026), réglables par le gérant.
--
-- Nouvelles tables (RLS activé, sans politique : accès uniquement par les
-- fonctions ci-dessous). Aucune table existante n'est modifiée. Relançable.
-- ---------------------------------------------------------------------------

begin;

create table if not exists public.mep_preparations (
  id                    uuid primary key default gen_random_uuid(),
  restaurant_id         uuid not null references public.restaurants(id) on delete cascade,
  nom                   text not null default 'Shawarma' check (length(trim(nom)) between 1 and 40),
  actif                 boolean not null default true,
  horizon_min           integer not null default 45 check (horizon_min between 10 and 240),
  conservation_min      integer not null default 90 check (conservation_min between 10 and 600),
  part_pct              integer not null default 80 check (part_pct between 10 and 200),
  lot_min               integer not null default 2 check (lot_min between 1 and 50),
  lot_max               integer not null default 6 check (lot_max between 1 and 100),
  relance               integer not null default 1 check (relance between 0 and 50),
  seuil_creux           integer not null default 2 check (seuil_creux between 1 and 50),
  heure_debut           text not null default '12:00',
  derniere_proposition  text not null default '22:30',
  cree_le               timestamptz not null default now(),
  modifie_le            timestamptz not null default now(),
  unique (restaurant_id, nom),
  check (lot_min <= lot_max)
);

create table if not exists public.mep_preparation_produits (
  preparation_id uuid not null references public.mep_preparations(id) on delete cascade,
  produit_id     uuid not null references public.produits(id) on delete cascade,
  portions       numeric(6, 2) not null default 1 check (portions > 0),
  primary key (preparation_id, produit_id)
);
create index if not exists mep_preparation_produits_produit_idx
  on public.mep_preparation_produits (produit_id);

-- Un lot = N préparés d'un coup. report = restants du lot précédent repris
-- dans celui-ci (report_depuis = âge des plus anciens). retires = jetés.
create table if not exists public.mep_lots (
  id             uuid primary key default gen_random_uuid(),
  restaurant_id  uuid not null references public.restaurants(id) on delete cascade,
  preparation_id uuid not null references public.mep_preparations(id) on delete cascade,
  quantite       integer not null check (quantite between 0 and 500),
  report         integer not null default 0 check (report between 0 and 500),
  report_depuis  timestamptz,
  retires        integer not null default 0 check (retires between 0 and 1000),
  propose        integer,
  statut         text not null default 'ouvert' check (statut in ('ouvert', 'enchaine')),
  lance_le       timestamptz not null default now(),
  lance_par      uuid references public.utilisateurs(id) on delete set null,
  clos_le        timestamptz
);
create index if not exists mep_lots_preparation_idx on public.mep_lots (preparation_id, lance_le desc);

alter table public.mep_preparations enable row level security;
alter table public.mep_preparation_produits enable row level security;
alter table public.mep_lots enable row level security;

-- "HH:MM" -> time, null si invalide.
create or replace function public.mep_heure(p text)
returns time
language plpgsql immutable
as $fn$
begin
  if p is null or trim(p) !~ '^([01]?[0-9]|2[0-3]):[0-5][0-9]$' then
    return null;
  end if;
  return trim(p)::time;
end;
$fn$;

-- Établissement visé : le sien, un établissement autorisé, ou tout (admin).
-- Même règle que stock_cuisine (090).
create or replace function public.mep_restaurant(v public.utilisateurs, p_restaurant_id uuid)
returns uuid
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v_rest_id uuid := coalesce(p_restaurant_id, v.restaurant_id);
begin
  if v_rest_id <> v.restaurant_id then
    if v.role::text not in ('manager', 'admin') or (
      v.role::text <> 'admin' and not exists (
        select 1 from public.acces_restaurants
        where utilisateur_id = v.id and restaurant_id = v_rest_id)
    ) then
      raise exception 'Accès refusé à cet établissement';
    end if;
  end if;
  return v_rest_id;
end;
$fn$;

-- Plats de la préparation vendus entre deux instants (commandes non annulées).
create or replace function public.mep_vendus(p_prep_id uuid, p_rest_id uuid, p_de timestamptz, p_a timestamptz)
returns numeric
language sql stable security definer set search_path = public
as $fn$
  select coalesce(sum(lc.quantite * pp.portions), 0)
  from public.mep_preparation_produits pp
  join public.lignes_commande lc on lc.produit_id = pp.produit_id
  join public.commandes c on c.id = lc.commande_id
  where pp.preparation_id = p_prep_id
    and c.restaurant_id = p_rest_id
    and c.statut <> 'annulee'
    and c.created_at >= p_de and c.created_at < p_a;
$fn$;

-- ---------------------------------------------------------------------------
-- Calcul d'une préparation à un instant donné (interne, testable).
-- ---------------------------------------------------------------------------
create or replace function public.mep_calcul(p_prep public.mep_preparations, p_maintenant timestamptz)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v_loc          timestamp := p_maintenant at time zone 'Africa/Lome';
  v_jour         date := (p_maintenant at time zone 'Africa/Lome')::date;
  v_heure        time := (p_maintenant at time zone 'Africa/Lome')::time;
  v_debut        time := coalesce(public.mep_heure(p_prep.heure_debut), '12:00'::time);
  v_derniere     time := coalesce(public.mep_heure(p_prep.derniere_proposition), '22:30'::time);
  v_horizon      interval := make_interval(mins => p_prep.horizon_min);
  v_lot          public.mep_lots%rowtype;
  v_a_lot        boolean := false;
  v_vendus       integer := 0;
  v_restants     integer := 0;
  v_reste_report integer := 0;
  v_reste_lot    integer := 0;
  v_age          integer;
  v_age_ancien   integer;
  v_a_retirer    integer := 0;
  v_jours        date[];
  v_nb           integer := 0;
  v_jours14      date[];
  v_nb14         integer := 0;
  v_attendus     numeric := 0;
  v_hist_avant   numeric := 0;
  v_auj_avant    numeric := 0;
  v_auj_total    numeric := 0;
  v_facteur      numeric := 1;
  v_cible        integer;
  v_n            integer;
  v_raison       text;
  v_prop         jsonb;
  v_produits     jsonb;
begin
  select coalesce(jsonb_agg(p.nom order by p.nom), '[]'::jsonb) into v_produits
  from public.mep_preparation_produits pp join public.produits p on p.id = pp.produit_id
  where pp.preparation_id = p_prep.id;

  -- Lot ouvert du jour.
  select * into v_lot from public.mep_lots
  where preparation_id = p_prep.id and statut = 'ouvert'
    and (lance_le at time zone 'Africa/Lome')::date = v_jour
    and lance_le <= p_maintenant
  order by lance_le desc limit 1;
  v_a_lot := found;

  if v_a_lot then
    v_vendus := ceil(public.mep_vendus(p_prep.id, p_prep.restaurant_id, v_lot.lance_le, p_maintenant + interval '1 second'))::int;
    -- Premiers servis : le report (plus ancien), puis le lot.
    v_restants := greatest(0, v_lot.quantite + v_lot.report - v_vendus - v_lot.retires);
    v_reste_report := least(v_restants, greatest(0, v_lot.report - v_vendus - v_lot.retires));
    v_reste_lot := v_restants - v_reste_report;
    v_age := floor(extract(epoch from p_maintenant - v_lot.lance_le) / 60)::int;
    v_age_ancien := case when v_reste_report > 0
      then floor(extract(epoch from p_maintenant - coalesce(v_lot.report_depuis, v_lot.lance_le)) / 60)::int
      else v_age end;
    v_a_retirer :=
        (case when v_reste_report > 0 and v_age_ancien >= p_prep.conservation_min then v_reste_report else 0 end)
      + (case when v_reste_lot > 0 and v_age >= p_prep.conservation_min then v_reste_lot else 0 end);
  end if;

  -- Jours de comparaison : les 4 derniers mêmes jours de la semaine ouverts
  -- et les 14 derniers jours ouverts ; moyenne des deux (moitié-moitié),
  -- ou les 14 jours seuls s'il y a moins de 2 mêmes jours.
  select array_agg(j order by j desc) into v_jours
  from (select v_jour - 7 * k as j from generate_series(1, 4) k) t
  where exists (
    select 1 from public.commandes c
    where c.restaurant_id = p_prep.restaurant_id and c.statut <> 'annulee'
      and c.created_at >= (t.j::timestamp at time zone 'Africa/Lome')
      and c.created_at <  ((t.j + 1)::timestamp at time zone 'Africa/Lome'));
  select array_agg(j order by j desc) into v_jours14
  from (select v_jour - k as j from generate_series(1, 14) k) t
  where exists (
    select 1 from public.commandes c
    where c.restaurant_id = p_prep.restaurant_id and c.statut <> 'annulee'
      and c.created_at >= (t.j::timestamp at time zone 'Africa/Lome')
      and c.created_at <  ((t.j + 1)::timestamp at time zone 'Africa/Lome'));
  v_nb := coalesce(array_length(v_jours, 1), 0);
  v_nb14 := coalesce(array_length(v_jours14, 1), 0);

  if v_nb14 > 0 then
    select coalesce(sum(public.mep_vendus(p_prep.id, p_prep.restaurant_id,
                          ((j + v_heure) at time zone 'Africa/Lome'),
                          ((j + v_heure) at time zone 'Africa/Lome') + v_horizon)), 0) / v_nb14,
           coalesce(sum(case when v_heure > v_debut then public.mep_vendus(p_prep.id, p_prep.restaurant_id,
                          ((j + v_debut) at time zone 'Africa/Lome'),
                          ((j + v_heure) at time zone 'Africa/Lome')) else 0 end), 0) / v_nb14
    into v_attendus, v_hist_avant
    from unnest(v_jours14) j;
    if v_nb >= 2 then
      select (v_attendus + coalesce(sum(public.mep_vendus(p_prep.id, p_prep.restaurant_id,
                          ((j + v_heure) at time zone 'Africa/Lome'),
                          ((j + v_heure) at time zone 'Africa/Lome') + v_horizon)), 0) / v_nb) / 2,
             (v_hist_avant + coalesce(sum(case when v_heure > v_debut then public.mep_vendus(p_prep.id, p_prep.restaurant_id,
                          ((j + v_debut) at time zone 'Africa/Lome'),
                          ((j + v_heure) at time zone 'Africa/Lome')) else 0 end), 0) / v_nb) / 2
      into v_attendus, v_hist_avant
      from unnest(v_jours) j;
    end if;
  end if;

  if v_heure > v_debut then
    v_auj_avant := public.mep_vendus(p_prep.id, p_prep.restaurant_id,
                     ((v_jour + v_debut) at time zone 'Africa/Lome'), p_maintenant + interval '1 second');
    v_facteur := least(1.6, greatest(0.6, (v_auj_avant + 2) / (v_hist_avant + 2)));
  end if;
  v_auj_total := public.mep_vendus(p_prep.id, p_prep.restaurant_id,
                   (v_jour::timestamp at time zone 'Africa/Lome'), p_maintenant + interval '1 second');

  v_cible := round(v_attendus * v_facteur * p_prep.part_pct / 100.0)::int;

  if not p_prep.actif then
    v_raison := 'inactive';
  elsif jsonb_array_length(v_produits) = 0 then
    v_raison := 'sans_produits';
  elsif v_a_retirer > 0 then
    v_raison := 'a_retirer';
  elsif v_heure < v_debut or v_heure > v_derniere then
    v_raison := 'hors_horaires';
  elsif v_nb14 = 0 then
    v_raison := 'sans_historique';
  elsif v_restants > p_prep.relance then
    v_raison := 'en_cours';
  elsif v_cible < p_prep.seuil_creux then
    v_raison := 'creux';
  else
    v_n := least(p_prep.lot_max, greatest(p_prep.lot_min, v_cible)) - v_restants;
    if v_n < p_prep.lot_min then
      v_raison := 'assez';
    else
      v_raison := 'a_lancer';
      v_prop := jsonb_build_object('quantite', v_n, 'cible', v_cible);
    end if;
  end if;

  return jsonb_build_object(
    'id', p_prep.id,
    'nom', p_prep.nom,
    'actif', p_prep.actif,
    'produits', v_produits,
    'conservation_min', p_prep.conservation_min,
    'horizon_min', p_prep.horizon_min,
    'lot', case when v_a_lot then jsonb_build_object(
        'id', v_lot.id,
        'quantite', v_lot.quantite,
        'report', v_lot.report,
        'retires', v_lot.retires,
        'vendus', v_vendus,
        'restants', v_restants,
        'lance_le', v_lot.lance_le,
        'lance_par', (select nom from public.utilisateurs where id = v_lot.lance_par),
        'age_min', v_age,
        'age_plus_ancien_min', v_age_ancien
      ) end,
    'restants', v_restants,
    'a_retirer', v_a_retirer,
    'proposition', v_prop,
    'raison', v_raison,
    'prevision', jsonb_build_object(
      'attendus', round(v_attendus * v_facteur, 1),
      'habituel', round(v_attendus, 1),
      'rythme', round(v_facteur, 2),
      'vendus_aujourdhui', ceil(v_auj_total)::int,
      'habituel_a_cette_heure', round(v_hist_avant, 1),
      'jours_compares', v_nb14,
      'memes_jours_compares', v_nb
    ),
    'aujourdhui', (
      select jsonb_build_object(
        'lots', count(*),
        'prepares', coalesce(sum(l.quantite), 0),
        'retires', coalesce(sum(l.retires), 0))
      from public.mep_lots l
      where l.preparation_id = p_prep.id and (l.lance_le at time zone 'Africa/Lome')::date = v_jour)
  );
end;
$fn$;

-- ---------------------------------------------------------------------------
-- État pour l'écran cuisine. Cuisinier : préparations de son poste.
-- Gérant / admin : toutes.
-- ---------------------------------------------------------------------------
create or replace function public.mep_etat(p_restaurant_id uuid default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_poste   text;
  v_preps   jsonb;
begin
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
  v_rest_id := public.mep_restaurant(v, p_restaurant_id);
  v_poste := public.poste_employe(v);

  select coalesce(jsonb_agg(public.mep_calcul(p, now()) order by p.nom), '[]'::jsonb) into v_preps
  from public.mep_preparations p
  where p.restaurant_id = v_rest_id and p.actif
    and (v_poste is null or exists (
      select 1 from public.mep_preparation_produits pp
      join public.produits pr on pr.id = pp.produit_id
      join public.me_activites a on a.id = pr.activite_id
      where pp.preparation_id = p.id and a.poste_preparation = v_poste));

  return jsonb_build_object(
    'restaurant_id', v_rest_id,
    'maintenant', to_char(now() at time zone 'Africa/Lome', 'YYYY-MM-DD"T"HH24:MI:SS'),
    'preparations', v_preps
  );
end;
$fn$;

-- ---------------------------------------------------------------------------
-- La cuisine lance un lot de p_quantite. Les restants encore bons du lot
-- précédent sont repris ; les trop anciens sont comptés comme retirés.
-- Deux appuis en moins de 45 s (deux tablettes) ne font qu'un lot.
-- ---------------------------------------------------------------------------
create or replace function public.mep_lancer(p_preparation_id uuid, p_quantite integer, p_restaurant_id uuid default null)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_prep    public.mep_preparations%rowtype;
  v_lot     public.mep_lots%rowtype;
  v_calc    jsonb;
  v_report  integer := 0;
  v_reste_report integer := 0;
  v_depuis  timestamptz;
  v_trouve  boolean;
begin
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
  v_rest_id := public.mep_restaurant(v, p_restaurant_id);
  if p_quantite is null or p_quantite < 1 or p_quantite > 200 then
    raise exception 'Nombre invalide';
  end if;
  select * into v_prep from public.mep_preparations
  where id = p_preparation_id and restaurant_id = v_rest_id
  for update;
  if not found then
    raise exception 'Préparation inconnue';
  end if;

  select * into v_lot from public.mep_lots
  where preparation_id = v_prep.id and statut = 'ouvert'
    and (lance_le at time zone 'Africa/Lome')::date = (now() at time zone 'Africa/Lome')::date
  order by lance_le desc limit 1
  for update;

  v_trouve := found;
  -- État juste avant le lancement : proposition affichée, restants, trop anciens.
  v_calc := public.mep_calcul(v_prep, now());

  if v_trouve then
    if v_lot.lance_le > now() - interval '45 seconds' then
      return public.mep_etat(v_rest_id);
    end if;
    v_report := greatest(0, (v_calc->>'restants')::int - (v_calc->>'a_retirer')::int);
    if v_report > 0 then
      -- Plus anciens encore bons : ceux du report précédent s'il en reste, sinon ceux du lot.
      v_reste_report := greatest(0, v_lot.report - (v_calc->'lot'->>'vendus')::int - v_lot.retires);
      v_depuis := case
        when v_reste_report > 0 and (v_calc->'lot'->>'age_plus_ancien_min')::int < v_prep.conservation_min
          then coalesce(v_lot.report_depuis, v_lot.lance_le)
        else v_lot.lance_le end;
    end if;
    update public.mep_lots
    set statut = 'enchaine', clos_le = now(), retires = retires + (v_calc->>'a_retirer')::int
    where id = v_lot.id;
  end if;

  insert into public.mep_lots (restaurant_id, preparation_id, quantite, report, report_depuis, propose, lance_par)
  values (v_rest_id, v_prep.id, p_quantite, v_report, v_depuis,
          (v_calc->'proposition'->>'quantite')::int, v.id);

  return public.mep_etat(v_rest_id);
end;
$fn$;

-- La cuisine a jeté p_nombre shawarmas trop anciens (les plus anciens d'abord).
create or replace function public.mep_retirer(p_preparation_id uuid, p_nombre integer, p_restaurant_id uuid default null)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_prep    public.mep_preparations%rowtype;
  v_lot_id  uuid;
  v_calc    jsonb;
begin
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
  v_rest_id := public.mep_restaurant(v, p_restaurant_id);
  select * into v_prep from public.mep_preparations
  where id = p_preparation_id and restaurant_id = v_rest_id;
  if not found then
    raise exception 'Préparation inconnue';
  end if;
  v_calc := public.mep_calcul(v_prep, now());
  v_lot_id := (v_calc->'lot'->>'id')::uuid;
  if v_lot_id is null then
    raise exception 'Aucun lot en cours';
  end if;
  if p_nombre is null or p_nombre < 1 or p_nombre > (v_calc->>'restants')::int then
    raise exception 'Nombre invalide';
  end if;
  update public.mep_lots set retires = retires + p_nombre where id = v_lot_id;
  return public.mep_etat(v_rest_id);
end;
$fn$;

-- Correction du nombre réellement préparé dans le lot en cours.
create or replace function public.mep_corriger(p_preparation_id uuid, p_quantite integer, p_restaurant_id uuid default null)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_lot_id  uuid;
begin
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
  v_rest_id := public.mep_restaurant(v, p_restaurant_id);
  if p_quantite is null or p_quantite < 0 or p_quantite > 200 then
    raise exception 'Nombre invalide';
  end if;
  select l.id into v_lot_id from public.mep_lots l
  join public.mep_preparations p on p.id = l.preparation_id
  where l.preparation_id = p_preparation_id and p.restaurant_id = v_rest_id and l.statut = 'ouvert'
    and (l.lance_le at time zone 'Africa/Lome')::date = (now() at time zone 'Africa/Lome')::date
  order by l.lance_le desc limit 1;
  if v_lot_id is null then
    raise exception 'Aucun lot en cours';
  end if;
  update public.mep_lots set quantite = p_quantite where id = v_lot_id;
  return public.mep_etat(v_rest_id);
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Configuration (gérant / admin)
-- ---------------------------------------------------------------------------
create or replace function public.mep_config(p_restaurant_id uuid default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_jour    date := (now() at time zone 'Africa/Lome')::date;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.mep_restaurant(v, p_restaurant_id);

  return jsonb_build_object(
    'restaurant_id', v_rest_id,
    'preparations', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', p.id, 'nom', p.nom, 'actif', p.actif,
               'horizon_min', p.horizon_min, 'conservation_min', p.conservation_min,
               'part_pct', p.part_pct, 'lot_min', p.lot_min, 'lot_max', p.lot_max,
               'relance', p.relance, 'seuil_creux', p.seuil_creux,
               'heure_debut', p.heure_debut, 'derniere_proposition', p.derniere_proposition,
               'produits', (
                 select coalesce(jsonb_agg(jsonb_build_object(
                          'produit_id', pp.produit_id, 'nom', pr.nom, 'portions', pp.portions)
                        order by pr.nom), '[]'::jsonb)
                 from public.mep_preparation_produits pp
                 join public.produits pr on pr.id = pp.produit_id
                 where pp.preparation_id = p.id),
               'etat', public.mep_calcul(p, now()),
               'lots_du_jour', (
                 select coalesce(jsonb_agg(jsonb_build_object(
                          'lance_le', l.lance_le, 'quantite', l.quantite, 'report', l.report,
                          'retires', l.retires, 'propose', l.propose, 'statut', l.statut,
                          'lance_par', u.nom) order by l.lance_le), '[]'::jsonb)
                 from public.mep_lots l
                 left join public.utilisateurs u on u.id = l.lance_par
                 where l.preparation_id = p.id and (l.lance_le at time zone 'Africa/Lome')::date = v_jour)
             ) order by p.nom), '[]'::jsonb)
      from public.mep_preparations p where p.restaurant_id = v_rest_id
    ),
    'produits', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', p.id, 'nom', p.nom, 'activite', a.nom, 'poste', a.poste_preparation
             ) order by a.nom, p.nom), '[]'::jsonb)
      from public.produits p
      join public.me_activites a on a.id = p.activite_id
      where a.restaurant_id = v_rest_id and not coalesce(p.archive, false)
        and a.poste_preparation <> 'aucun'
    )
  );
end;
$fn$;

-- p_parametres : {"horizon_min": 45, "conservation_min": 90, ...} (clés absentes = inchangées).
-- p_produits : [{"produit_id": "...", "portions": 1}, ...]. p_id null = création.
create or replace function public.mep_enregistrer(
  p_id uuid, p_nom text, p_actif boolean, p_parametres jsonb, p_produits jsonb,
  p_restaurant_id uuid default null)
returns uuid
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_id      uuid := p_id;
  v_par     jsonb := coalesce(p_parametres, '{}'::jsonb);
  v_prep    public.mep_preparations%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.mep_restaurant(v, p_restaurant_id);

  if v_id is null then
    insert into public.mep_preparations (restaurant_id, nom, actif)
    values (v_rest_id, coalesce(nullif(trim(p_nom), ''), 'Shawarma'), coalesce(p_actif, true))
    returning id into v_id;
  end if;

  select * into v_prep from public.mep_preparations where id = v_id and restaurant_id = v_rest_id;
  if not found then
    raise exception 'Préparation inconnue';
  end if;

  if v_par ? 'heure_debut' and public.mep_heure(v_par->>'heure_debut') is null then
    raise exception 'Heure de début invalide';
  end if;
  if v_par ? 'derniere_proposition' and public.mep_heure(v_par->>'derniere_proposition') is null then
    raise exception 'Heure de dernière proposition invalide';
  end if;

  update public.mep_preparations set
    nom = coalesce(nullif(trim(p_nom), ''), nom),
    actif = coalesce(p_actif, actif),
    horizon_min = coalesce((v_par->>'horizon_min')::int, horizon_min),
    conservation_min = coalesce((v_par->>'conservation_min')::int, conservation_min),
    part_pct = coalesce((v_par->>'part_pct')::int, part_pct),
    lot_min = coalesce((v_par->>'lot_min')::int, lot_min),
    lot_max = coalesce((v_par->>'lot_max')::int, lot_max),
    relance = coalesce((v_par->>'relance')::int, relance),
    seuil_creux = coalesce((v_par->>'seuil_creux')::int, seuil_creux),
    heure_debut = coalesce(to_char(public.mep_heure(v_par->>'heure_debut'), 'HH24:MI'), heure_debut),
    derniere_proposition = coalesce(to_char(public.mep_heure(v_par->>'derniere_proposition'), 'HH24:MI'), derniere_proposition),
    modifie_le = now()
  where id = v_id;

  if p_produits is not null then
    delete from public.mep_preparation_produits where preparation_id = v_id;
    insert into public.mep_preparation_produits (preparation_id, produit_id, portions)
    select v_id, (e->>'produit_id')::uuid, coalesce((e->>'portions')::numeric, 1)
    from jsonb_array_elements(p_produits) e
    join public.produits p on p.id = (e->>'produit_id')::uuid
    join public.me_activites a on a.id = p.activite_id and a.restaurant_id = v_rest_id
    on conflict do nothing;
  end if;

  return v_id;
end;
$fn$;

create or replace function public.mep_supprimer(p_id uuid, p_restaurant_id uuid default null)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.mep_restaurant(v, p_restaurant_id);
  delete from public.mep_preparations where id = p_id and restaurant_id = v_rest_id;
end;
$fn$;

revoke execute on function public.mep_heure(text) from public, anon;
revoke execute on function public.mep_restaurant(public.utilisateurs, uuid) from public, anon, authenticated;
revoke execute on function public.mep_vendus(uuid, uuid, timestamptz, timestamptz) from public, anon, authenticated;
revoke execute on function public.mep_calcul(public.mep_preparations, timestamptz) from public, anon, authenticated;
revoke execute on function public.mep_etat(uuid) from public, anon;
revoke execute on function public.mep_lancer(uuid, integer, uuid) from public, anon;
revoke execute on function public.mep_retirer(uuid, integer, uuid) from public, anon;
revoke execute on function public.mep_corriger(uuid, integer, uuid) from public, anon;
revoke execute on function public.mep_config(uuid) from public, anon;
revoke execute on function public.mep_enregistrer(uuid, text, boolean, jsonb, jsonb, uuid) from public, anon;
revoke execute on function public.mep_supprimer(uuid, uuid) from public, anon;
grant execute on function public.mep_etat(uuid) to authenticated;
grant execute on function public.mep_lancer(uuid, integer, uuid) to authenticated;
grant execute on function public.mep_retirer(uuid, integer, uuid) to authenticated;
grant execute on function public.mep_corriger(uuid, integer, uuid) to authenticated;
grant execute on function public.mep_config(uuid) to authenticated;
grant execute on function public.mep_enregistrer(uuid, text, boolean, jsonb, jsonb, uuid) to authenticated;
grant execute on function public.mep_supprimer(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Préparation « Shawarma » créée pour chaque établissement actif qui vend des
-- shawarmas au poste cuisine et n'a encore aucune préparation. Plats repris :
-- ceux dont le nom contient « shawarma », sauf poulet, KFC et « shawarma 2 »
-- (garnitures différentes, ou taille inconnue). Le gérant ajuste ensuite.
-- ---------------------------------------------------------------------------
with cibles as (
  select r.id as restaurant_id
  from public.restaurants r
  where coalesce(r.actif, true)
    and not exists (select 1 from public.mep_preparations m where m.restaurant_id = r.id)
    and exists (
      select 1 from public.produits p
      join public.me_activites a on a.id = p.activite_id
      where a.restaurant_id = r.id and a.poste_preparation = 'cuisine'
        and not coalesce(p.archive, false)
        and p.nom ilike '%shawarma%' and p.nom !~* '(poulet|kfc|shawarma 2)')
),
nouvelles as (
  insert into public.mep_preparations (restaurant_id, nom)
  select restaurant_id, 'Shawarma' from cibles
  returning id, restaurant_id
)
insert into public.mep_preparation_produits (preparation_id, produit_id, portions)
select n.id, p.id, 1
from nouvelles n
join public.me_activites a on a.restaurant_id = n.restaurant_id and a.poste_preparation = 'cuisine'
join public.produits p on p.activite_id = a.id
where not coalesce(p.archive, false)
  and p.nom ilike '%shawarma%' and p.nom !~* '(poulet|kfc|shawarma 2)';

commit;

-- 095 - Mise en place : suivi du gérant et de l'admin
-- ---------------------------------------------------------------------------
-- Sans plein écran ni sonnerie chez eux :
--   * bilan du soir : lots lancés, shawarmas servis d'avance, jetés ;
--   * rappel quand un lot proposé n'est pas lancé après [rappel_min] minutes
--     (10 par défaut, réglable) : mep_etat note depuis quand la proposition
--     attend (propose_depuis), mep_lancer l'efface.
-- mep_etat devient volatile (il écrit propose_depuis) : l'application
-- l'appelle déjà en POST. Relançable. Seules les fonctions ci-dessous changent.
-- ---------------------------------------------------------------------------

begin;

alter table public.mep_preparations
  add column if not exists rappel_min integer not null default 10,
  add column if not exists propose_depuis timestamptz,
  add column if not exists propose_quantite integer;

do $$ begin
  alter table public.mep_preparations
    add constraint mep_preparations_rappel_min_check check (rappel_min between 1 and 120);
exception when duplicate_object then null;
end $$;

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
  v_attente      integer;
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

  -- Lot proposé et pas encore lancé : depuis quand (noté par mep_etat).
  if v_raison = 'a_lancer' and p_prep.propose_depuis is not null then
    v_attente := greatest(0, floor(extract(epoch from p_maintenant - p_prep.propose_depuis) / 60)::int);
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
    'propose_depuis', case when v_attente is not null then p_prep.propose_depuis end,
    'attente_min', v_attente,
    'rappel_min', p_prep.rappel_min,
    'en_retard', coalesce(v_attente >= p_prep.rappel_min, false),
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
      -- Servis d'avance = préparés - jetés - encore prêts (chaque préparé est
      -- servi, jeté ou encore là ; les repris ne comptent qu'une fois).
      select jsonb_build_object(
        'lots', count(*),
        'prepares', coalesce(sum(l.quantite), 0),
        'retires', coalesce(sum(l.retires), 0),
        'servis_davance', greatest(0, coalesce(sum(l.quantite), 0) - coalesce(sum(l.retires), 0) - v_restants))
      from public.mep_lots l
      where l.preparation_id = p_prep.id and (l.lance_le at time zone 'Africa/Lome')::date = v_jour)
  );
end;
$fn$;

create or replace function public.mep_etat(p_restaurant_id uuid default null)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_poste   text;
  v_preps   jsonb := '[]'::jsonb;
  v_prep    public.mep_preparations%rowtype;
  v_calc    jsonb;
begin
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
  v_rest_id := public.mep_restaurant(v, p_restaurant_id);
  v_poste := public.poste_employe(v);

  for v_prep in
    select p.* from public.mep_preparations p
    where p.restaurant_id = v_rest_id and p.actif
      and (v_poste is null or exists (
        select 1 from public.mep_preparation_produits pp
        join public.produits pr on pr.id = pp.produit_id
        join public.me_activites a on a.id = pr.activite_id
        where pp.preparation_id = p.id and a.poste_preparation = v_poste))
    order by p.nom
  loop
    v_calc := public.mep_calcul(v_prep, now());
    -- Note depuis quand un lot est proposé sans être lancé (rappel au gérant).
    if v_calc->>'raison' = 'a_lancer' and v_prep.propose_depuis is null then
      update public.mep_preparations set propose_depuis = now(),
        propose_quantite = (v_calc->'proposition'->>'quantite')::int
      where id = v_prep.id and propose_depuis is null
      returning * into v_prep;
      v_calc := public.mep_calcul(v_prep, now());
    elsif v_calc->>'raison' <> 'a_lancer' and v_prep.propose_depuis is not null then
      update public.mep_preparations set propose_depuis = null, propose_quantite = null
      where id = v_prep.id and propose_depuis is not null;
    end if;
    v_preps := v_preps || jsonb_build_array(v_calc);
  end loop;

  return jsonb_build_object(
    'restaurant_id', v_rest_id,
    'maintenant', to_char(now() at time zone 'Africa/Lome', 'YYYY-MM-DD"T"HH24:MI:SS'),
    'preparations', v_preps
  );
end;
$fn$;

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

  update public.mep_preparations set propose_depuis = null, propose_quantite = null
  where id = v_prep.id and propose_depuis is not null;

  insert into public.mep_lots (restaurant_id, preparation_id, quantite, report, report_depuis, propose, lance_par)
  values (v_rest_id, v_prep.id, p_quantite, v_report, v_depuis,
          (v_calc->'proposition'->>'quantite')::int, v.id);

  return public.mep_etat(v_rest_id);
end;
$fn$;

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
               'relance', p.relance, 'seuil_creux', p.seuil_creux, 'rappel_min', p.rappel_min,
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
    rappel_min = coalesce((v_par->>'rappel_min')::int, rappel_min),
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

revoke execute on function public.mep_calcul(public.mep_preparations, timestamptz) from public, anon, authenticated;
revoke execute on function public.mep_etat(uuid) from public, anon;
revoke execute on function public.mep_lancer(uuid, integer, uuid) from public, anon;
revoke execute on function public.mep_config(uuid) from public, anon;
revoke execute on function public.mep_enregistrer(uuid, text, boolean, jsonb, jsonb, uuid) from public, anon;
grant execute on function public.mep_etat(uuid) to authenticated;
grant execute on function public.mep_lancer(uuid, integer, uuid) to authenticated;
grant execute on function public.mep_config(uuid) to authenticated;
grant execute on function public.mep_enregistrer(uuid, text, boolean, jsonb, jsonb, uuid) to authenticated;

commit;

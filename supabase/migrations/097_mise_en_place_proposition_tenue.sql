-- 097 - Mise en place : le lot proposé reste affiché jusqu'à ce que la cuisine agisse
-- ---------------------------------------------------------------------------
-- Demande du 23 déc. (22 h 57) : le plein écran « Démarrez N shawarmas » ne
-- doit pas disparaître tant que la cuisine n'a pas lancé le lot (« C'est
-- parti ») ou ne l'a pas reporté (« Plus tard »), même si une nouvelle
-- commande passe devant. L'écran cuisine le remet déjà après l'accusé de
-- réception ; ici, le serveur garde la proposition même si la prévision
-- baisse ou si l'heure de dernière proposition passe, pendant au plus
-- l'horizon de la prévision (45 min par défaut). Seule mep_calcul change.
-- ---------------------------------------------------------------------------

begin;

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
  elsif v_restants > p_prep.relance
     or (v_a_lot and v_restants > 0 and v_vendus = 0) then
    -- Assez de prêts, ou lot tout juste lancé dont rien n'est encore vendu.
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
  -- Lot déjà proposé à la cuisine : il reste affiché tant qu'elle ne l'a ni
  -- lancé ni reporté, même si la prévision baisse ou si l'heure de dernière
  -- proposition passe, pendant au plus l'horizon de la prévision (45 min).
  if v_raison in ('creux', 'assez', 'hors_horaires')
     and p_prep.propose_depuis is not null and coalesce(p_prep.propose_quantite, 0) > 0
     and p_maintenant < p_prep.propose_depuis + v_horizon then
    v_raison := 'a_lancer';
    v_prop := jsonb_build_object('quantite', p_prep.propose_quantite, 'cible', greatest(coalesce(v_cible, 0), p_prep.propose_quantite));
  end if;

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

revoke execute on function public.mep_calcul(public.mep_preparations, timestamptz) from public, anon, authenticated;

commit;

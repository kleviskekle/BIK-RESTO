-- 009 - Interface Admin : performance des activites, previsions, charges,
--       plan d'epargne. Vue consolidee de TOUS les etablissements
--       (p_restaurant_id null) ou d'un seul.
-- Prerequis : migrations 001 a 008.
-- Script relancable (idempotent). Tout ou rien (transaction).
--
-- Conventions :
--   * CA = lignes des commandes non annulees (vendu), jour = date UTC.
--   * Echeance "avant le 5" : prochain 5 du mois (ce mois-ci si on est avant
--     le 5, sinon le mois suivant).
--   * Le plan d'epargne est un calcul (sans IA externe) :
--       capacite = ventes prevues jusqu'a l'echeance
--                - charges non payees dues d'ici l'echeance
--                - achats de stock estimes (moyenne des 30 derniers jours)
--                - reserve de securite (10 % des ventes prevues)
--       epargne conseillee = capacite x taux choisi (si capacite > 0)

begin;

-- -----------------------------------------------------------------------------
-- Helpers
-- -----------------------------------------------------------------------------
create or replace function public.prochaine_echeance_5(p_jour date default current_date)
returns date
language sql
immutable
as $fn$
  select case
    when extract(day from p_jour) <= 5 then (date_trunc('month', p_jour) + interval '4 days')::date
    else (date_trunc('month', p_jour) + interval '1 month 4 days')::date
  end;
$fn$;

-- Etablissements vises : un seul ou tous
create or replace function public.restaurants_vises(p_restaurant_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = public
as $fn$
  select r.id from public.restaurants r
  where p_restaurant_id is null or r.id = p_restaurant_id;
$fn$;

revoke execute on function public.restaurants_vises(uuid) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- Liste des etablissements (filtre de l'admin)
-- -----------------------------------------------------------------------------
create or replace function public.admin_restaurants()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', r.id,
             'nom', r.nom,
             'activites', coalesce((
               select jsonb_agg(jsonb_build_object('id', a.id, 'nom', a.nom) order by a.nom)
               from public.me_activites a where a.restaurant_id = r.id
             ), '[]'::jsonb)
           ) order by r.nom)
    from public.restaurants r
  ), '[]'::jsonb);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Performance des activites sur p_jours jours (vs periode precedente)
-- Les activites de meme nom sont regroupees entre etablissements.
-- -----------------------------------------------------------------------------
create or replace function public.admin_performance(p_restaurant_id uuid, p_jours int default 30)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_jours int := greatest(1, least(coalesce(p_jours, 30), 365));
  v_debut date := current_date - (greatest(1, least(coalesce(p_jours, 30), 365)) - 1);
  v_debut_prec date := current_date - (2 * greatest(1, least(coalesce(p_jours, 30), 365)) - 1);
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['admin']);

  with
  restos as (select public.restaurants_vises(p_restaurant_id) as id),
  ventes as (
    select lower(a.nom) as cle, (c.created_at at time zone 'UTC')::date as jour,
           lc.quantite as q, lc.quantite * lc.prix_unitaire_cfa as m
    from public.lignes_commande lc
    join public.commandes c on c.id = lc.commande_id
    join public.produits p on p.id = lc.produit_id
    join public.me_activites a on a.id = p.activite_id
    where c.restaurant_id in (select id from restos)
    and c.statut <> 'annulee'
    and c.created_at >= v_debut_prec
  ),
  charges as (
    select lower(a.nom) as cle, d.montant_cfa as m
    from public.depenses d
    left join public.me_activites a on a.id = d.activite_id
    where d.restaurant_id in (select id from restos)
    and coalesce(d.date_echeance, (d.created_at at time zone 'UTC')::date) between v_debut and current_date
  ),
  acts as (
    select distinct on (lower(a.nom)) lower(a.nom) as cle, a.nom
    from public.me_activites a
    where a.restaurant_id in (select id from restos)
    order by lower(a.nom), a.nom
  )
  select jsonb_build_object(
    'jours', v_jours,
    'debut', v_debut,
    'fin', current_date,
    'ca', round(coalesce((select sum(m) from ventes where jour >= v_debut), 0))::bigint,
    'ca_precedent', round(coalesce((select sum(m) from ventes where jour < v_debut), 0))::bigint,
    'charges', round(coalesce((select sum(m) from charges), 0))::bigint,
    'charges_non_affectees', round(coalesce((select sum(m) from charges where cle is null), 0))::bigint,
    'activites', coalesce((
      select jsonb_agg(x order by (x->>'ca')::bigint desc, x->>'activite')
      from (
        select jsonb_build_object(
          'activite', acts.nom,
          'ca', round(coalesce((select sum(m) from ventes s where s.cle = acts.cle and s.jour >= v_debut), 0))::bigint,
          'ca_precedent', round(coalesce((select sum(m) from ventes s where s.cle = acts.cle and s.jour < v_debut), 0))::bigint,
          'articles', coalesce((select sum(q) from ventes s where s.cle = acts.cle and s.jour >= v_debut), 0),
          'charges', round(coalesce((select sum(m) from charges ch where ch.cle = acts.cle), 0))::bigint
        ) as x
        from acts
      ) t
    ), '[]'::jsonb),
    'par_jour', coalesce((
      select jsonb_agg(jsonb_build_object(
               'jour', g::date,
               'ca', round(coalesce((select sum(m) from ventes s where s.jour = g::date), 0))::bigint
             ) order by g)
      from generate_series(v_debut, current_date, interval '1 day') g
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Previsions : ventes des 7 prochains jours, fin de mois, charges avant le 5
-- Methode : moyenne des 4 derniers memes jours de la semaine (sinon moyenne
-- journaliere des 28 derniers jours).
-- -----------------------------------------------------------------------------
create or replace function public.admin_previsions(p_restaurant_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_echeance date := public.prochaine_echeance_5(current_date);
  v_fin_mois date := (date_trunc('month', current_date) + interval '1 month - 1 day')::date;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['admin']);

  with
  restos as (select public.restaurants_vises(p_restaurant_id) as id),
  historique as (
    -- CA de chacun des 28 derniers jours complets (zeros compris)
    select g::date as jour,
           extract(isodow from g)::int as dow,
           coalesce((
             select sum(lc.quantite * lc.prix_unitaire_cfa)
             from public.lignes_commande lc
             join public.commandes c on c.id = lc.commande_id
             where c.restaurant_id in (select id from restos)
             and c.statut <> 'annulee'
             and (c.created_at at time zone 'UTC')::date = g::date
           ), 0) as ca
    from generate_series(current_date - 28, current_date - 1, interval '1 day') g
  ),
  moyennes as (
    select dow, avg(ca) as moy from historique group by dow
  ),
  moyenne_jour as (
    select coalesce(avg(ca), 0) as moy from historique
  ),
  futur as (
    select g::date as jour,
           coalesce((select m.moy from moyennes m where m.dow = extract(isodow from g)::int),
                    (select moy from moyenne_jour)) as prevu
    from generate_series(current_date + 1, greatest(current_date + 7, v_echeance, v_fin_mois), interval '1 day') g
  ),
  realise_mois as (
    select coalesce(sum(lc.quantite * lc.prix_unitaire_cfa), 0) as ca
    from public.lignes_commande lc
    join public.commandes c on c.id = lc.commande_id
    where c.restaurant_id in (select id from restos)
    and c.statut <> 'annulee'
    and c.created_at >= date_trunc('month', current_date)
  ),
  a_payer as (
    select d.id, d.libelle, d.categorie, d.montant_cfa, d.date_echeance, r.nom as restaurant
    from public.depenses d
    join public.restaurants r on r.id = d.restaurant_id
    where d.restaurant_id in (select id from restos)
    and not coalesce(d.est_paye, true)
    and d.date_echeance is not null
    and d.date_echeance <= v_echeance
  )
  select jsonb_build_object(
    'echeance', v_echeance,
    'moyenne_jour', round((select moy from moyenne_jour))::bigint,
    'jours_historique', (select count(*) from historique where ca > 0),
    'semaine', coalesce((
      select jsonb_agg(jsonb_build_object('jour', jour, 'prevu', round(prevu)::bigint) order by jour)
      from futur where jour <= current_date + 7
    ), '[]'::jsonb),
    'mois_realise', round((select ca from realise_mois))::bigint,
    'mois_prevu', round((select ca from realise_mois)
                   + coalesce((select sum(prevu) from futur where jour <= v_fin_mois), 0))::bigint,
    'ventes_avant_echeance', round(coalesce((select sum(prevu) from futur where jour < v_echeance), 0))::bigint,
    'charges_avant_echeance', round(coalesce((select sum(montant_cfa) from a_payer), 0))::bigint,
    'charges_a_payer', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'libelle', libelle, 'categorie', categorie,
               'montant', round(montant_cfa)::bigint, 'date_echeance', date_echeance,
               'restaurant', restaurant, 'en_retard', date_echeance < current_date
             ) order by date_echeance, libelle)
      from a_payer
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Charges (depenses) : liste, creation / modification, paiement, suppression
-- -----------------------------------------------------------------------------
create or replace function public.admin_charges(p_restaurant_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', d.id,
             'restaurant_id', d.restaurant_id,
             'restaurant', r.nom,
             'activite_id', d.activite_id,
             'activite', a.nom,
             'categorie', d.categorie,
             'libelle', d.libelle,
             'montant', round(d.montant_cfa)::bigint,
             'date_echeance', d.date_echeance,
             'est_paye', coalesce(d.est_paye, true)
           ) order by coalesce(d.est_paye, true), d.date_echeance nulls last, d.libelle)
    from public.depenses d
    join public.restaurants r on r.id = d.restaurant_id
    left join public.me_activites a on a.id = d.activite_id
    where d.restaurant_id in (select public.restaurants_vises(p_restaurant_id))
    and (
      not coalesce(d.est_paye, true)
      or coalesce(d.date_echeance, (d.created_at at time zone 'UTC')::date) >= current_date - 60
    )
  ), '[]'::jsonb);
end;
$fn$;

create or replace function public.admin_enregistrer_charge(
  p_id uuid,
  p_restaurant_id uuid,
  p_activite_id uuid,
  p_categorie text,
  p_libelle text,
  p_montant numeric,
  p_date_echeance date,
  p_est_paye boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_libelle text := trim(coalesce(p_libelle, ''));
  v_id uuid;
begin
  v := public.exiger_employe(array['admin']);

  if not exists (select 1 from public.restaurants where id = p_restaurant_id) then
    raise exception 'ETABLISSEMENT_INVALIDE';
  end if;
  if p_categorie is null or p_categorie not in ('achat_stock', 'loyer', 'salaire', 'electricite', 'impot', 'autre') then
    raise exception 'CATEGORIE_INVALIDE';
  end if;
  if length(v_libelle) < 2 or length(v_libelle) > 255 then
    raise exception 'LIBELLE_INVALIDE';
  end if;
  if p_montant is null or p_montant <= 0 or p_montant > 1000000000 or p_montant <> round(p_montant) then
    raise exception 'MONTANT_INVALIDE';
  end if;
  if p_activite_id is not null and not exists (
    select 1 from public.me_activites where id = p_activite_id and restaurant_id = p_restaurant_id
  ) then
    raise exception 'ACTIVITE_INVALIDE';
  end if;

  if p_id is null then
    insert into public.depenses (restaurant_id, activite_id, categorie, libelle, montant_cfa, date_echeance, est_paye)
    values (p_restaurant_id, p_activite_id, p_categorie, v_libelle, p_montant, p_date_echeance, coalesce(p_est_paye, false))
    returning id into v_id;
  else
    update public.depenses
    set restaurant_id = p_restaurant_id,
        activite_id = p_activite_id,
        categorie = p_categorie,
        libelle = v_libelle,
        montant_cfa = p_montant,
        date_echeance = p_date_echeance,
        est_paye = coalesce(p_est_paye, false)
    where id = p_id
    returning id into v_id;
    if v_id is null then
      raise exception 'CHARGE_INTROUVABLE';
    end if;
  end if;

  return jsonb_build_object('id', v_id);
end;
$fn$;

create or replace function public.admin_payer_charge(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['admin']);
  update public.depenses set est_paye = true where id = p_id;
  if not found then
    raise exception 'CHARGE_INTROUVABLE';
  end if;
  return jsonb_build_object('est_paye', true);
end;
$fn$;

create or replace function public.admin_supprimer_charge(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['admin']);
  delete from public.depenses where id = p_id;
  if not found then
    raise exception 'CHARGE_INTROUVABLE';
  end if;
  return jsonb_build_object('supprime', true);
end;
$fn$;

-- Reconduit loyers et salaires du mois precedant l'echeance vers l'echeance
-- (le 5), non payes. N'ajoute pas de doublon (meme libelle, meme mois).
create or replace function public.admin_reconduire_charges(p_restaurant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_echeance date := public.prochaine_echeance_5(current_date);
  v_source date := (date_trunc('month', public.prochaine_echeance_5(current_date)) - interval '1 month')::date;
  v_nb int;
begin
  v := public.exiger_employe(array['admin']);

  insert into public.depenses (restaurant_id, activite_id, categorie, libelle, montant_cfa, date_echeance, est_paye)
  select d.restaurant_id, d.activite_id, d.categorie, d.libelle, d.montant_cfa, v_echeance, false
  from public.depenses d
  where d.restaurant_id in (select public.restaurants_vises(p_restaurant_id))
  and d.categorie in ('loyer', 'salaire')
  and d.date_echeance >= v_source
  and d.date_echeance < (v_source + interval '1 month')::date
  and not exists (
    select 1 from public.depenses x
    where x.restaurant_id = d.restaurant_id
    and x.categorie = d.categorie
    and lower(x.libelle) = lower(d.libelle)
    and date_trunc('month', x.date_echeance) = date_trunc('month', v_echeance)
  );
  get diagnostics v_nb = row_count;

  return jsonb_build_object('reconduites', v_nb, 'echeance', v_echeance);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Plan d'epargne (calcul) + historique
-- -----------------------------------------------------------------------------
create or replace function public.admin_plan_epargne(p_restaurant_id uuid, p_taux int default 30)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_prev jsonb;
  v_taux int := greatest(0, least(coalesce(p_taux, 30), 100));
  v_echeance date := public.prochaine_echeance_5(current_date);
  v_jours int;
  v_ventes numeric;
  v_charges numeric;
  v_achats numeric;
  v_reserve numeric;
  v_capacite numeric;
  v_epargne numeric;
  v_semaines int;
begin
  v := public.exiger_employe(array['admin']);
  v_prev := public.admin_previsions(p_restaurant_id);

  v_jours := greatest(v_echeance - current_date, 0);
  v_ventes := coalesce((v_prev->>'ventes_avant_echeance')::numeric, 0);
  v_charges := coalesce((v_prev->>'charges_avant_echeance')::numeric, 0);

  -- Achats de stock : moyenne journaliere des 30 derniers jours x jours restants
  select coalesce(sum(d.montant_cfa), 0) / 30.0 * v_jours into v_achats
  from public.depenses d
  where d.restaurant_id in (select public.restaurants_vises(p_restaurant_id))
  and d.categorie = 'achat_stock'
  and coalesce(d.date_echeance, (d.created_at at time zone 'UTC')::date) > current_date - 30;

  v_reserve := v_ventes * 0.10;
  v_capacite := v_ventes - v_charges - v_achats - v_reserve;
  v_epargne := case when v_capacite > 0 then v_capacite * v_taux / 100.0 else 0 end;
  v_semaines := greatest(ceil(v_jours / 7.0)::int, 1);

  return jsonb_build_object(
    'echeance', v_echeance,
    'jours', v_jours,
    'taux', v_taux,
    'ventes_prevues', round(v_ventes)::bigint,
    'charges_a_payer', round(v_charges)::bigint,
    'achats_stock_estimes', round(v_achats)::bigint,
    'reserve_securite', round(v_reserve)::bigint,
    'capacite', round(v_capacite)::bigint,
    'epargne_conseillee', round(v_epargne)::bigint,
    'semaines', v_semaines,
    'versement_hebdo', round(v_epargne / v_semaines)::bigint,
    'epargne_mois', round(coalesce((
      select sum(e.montant_cfa) from public.epargnes e
      where e.restaurant_id in (select public.restaurants_vises(p_restaurant_id))
      and e.date_virement >= date_trunc('month', now())
    ), 0))::bigint,
    'epargne_totale', round(coalesce((
      select sum(e.montant_cfa) from public.epargnes e
      where e.restaurant_id in (select public.restaurants_vises(p_restaurant_id))
    ), 0))::bigint,
    'historique', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', e.id, 'montant', round(e.montant_cfa)::bigint, 'motif', e.motif,
               'date', e.date_virement, 'restaurant', r.nom
             ) order by e.date_virement desc)
      from (
        select * from public.epargnes e
        where e.restaurant_id in (select public.restaurants_vises(p_restaurant_id))
        order by e.date_virement desc
        limit 20
      ) e
      join public.restaurants r on r.id = e.restaurant_id
    ), '[]'::jsonb)
  );
end;
$fn$;

create or replace function public.admin_enregistrer_epargne(p_restaurant_id uuid, p_montant numeric, p_motif text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_id uuid;
begin
  v := public.exiger_employe(array['admin']);
  if not exists (select 1 from public.restaurants where id = p_restaurant_id) then
    raise exception 'ETABLISSEMENT_INVALIDE';
  end if;
  if p_montant is null or p_montant <= 0 or p_montant > 1000000000 or p_montant <> round(p_montant) then
    raise exception 'MONTANT_INVALIDE';
  end if;
  insert into public.epargnes (restaurant_id, montant_cfa, motif)
  values (p_restaurant_id, p_montant, nullif(trim(coalesce(p_motif, '')), ''))
  returning id into v_id;
  return jsonb_build_object('id', v_id);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Droits
-- -----------------------------------------------------------------------------
revoke execute on function public.admin_restaurants() from public, anon;
revoke execute on function public.admin_performance(uuid, int) from public, anon;
revoke execute on function public.admin_previsions(uuid) from public, anon;
revoke execute on function public.admin_charges(uuid) from public, anon;
revoke execute on function public.admin_enregistrer_charge(uuid, uuid, uuid, text, text, numeric, date, boolean) from public, anon;
revoke execute on function public.admin_payer_charge(uuid) from public, anon;
revoke execute on function public.admin_supprimer_charge(uuid) from public, anon;
revoke execute on function public.admin_reconduire_charges(uuid) from public, anon;
revoke execute on function public.admin_plan_epargne(uuid, int) from public, anon;
revoke execute on function public.admin_enregistrer_epargne(uuid, numeric, text) from public, anon;

grant execute on function public.admin_restaurants() to authenticated;
grant execute on function public.admin_performance(uuid, int) to authenticated;
grant execute on function public.admin_previsions(uuid) to authenticated;
grant execute on function public.admin_charges(uuid) to authenticated;
grant execute on function public.admin_enregistrer_charge(uuid, uuid, uuid, text, text, numeric, date, boolean) to authenticated;
grant execute on function public.admin_payer_charge(uuid) to authenticated;
grant execute on function public.admin_supprimer_charge(uuid) to authenticated;
grant execute on function public.admin_reconduire_charges(uuid) to authenticated;
grant execute on function public.admin_plan_epargne(uuid, int) to authenticated;
grant execute on function public.admin_enregistrer_epargne(uuid, numeric, text) to authenticated;

commit;

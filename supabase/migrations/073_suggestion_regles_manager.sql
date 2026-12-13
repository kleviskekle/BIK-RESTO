-- 073 - Gestion des règles de suggestion & suivi des performances (manager)
-- Nouvelles RPC : lister_suggestion_regles, enregistrer_suggestion_regle,
--                 supprimer_suggestion_regle, stats_suggestions_manager
-- Prérequis : migrations 001-072.
-- -----------------------------------------------------------------------------

-- ============================================================================
-- RPC : lister_suggestion_regles
-- Renvoie toutes les règles actives/inactives du restaurant.
-- ============================================================================
create or replace function public.lister_suggestion_regles()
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

  return coalesce(
    (select jsonb_agg(
       jsonb_build_object(
         'id',                     r.id::text,
         'produit_declencheur_id', r.produit_declencheur_id::text,
         'produit_declencheur_nom',pd.nom,
         'activite_declencheur_id',r.activite_declencheur_id::text,
         'activite_declencheur_nom',ad.nom,
         'produit_suggere_id',     r.produit_suggere_id::text,
         'produit_suggere_nom',    ps.nom,
         'produit_suggere_prix',   round(ps.prix_vente_cfa)::int,
         'libelle',                r.libelle,
         'commission_percent',     r.commission_percent,
         'commission_montant_cfa', r.commission_montant_cfa,
         'priorite',               r.priorite,
         'actif',                  r.actif,
         'cree_le',                to_char(r.cree_le at time zone 'UTC',
                                           'YYYY-MM-DD"T"HH24:MI:SS"Z"')
       ) order by r.priorite desc, r.cree_le desc
     )
     from public.suggestion_regles r
     join public.produits ps on ps.id = r.produit_suggere_id
     left join public.produits pd on pd.id = r.produit_declencheur_id
     left join public.me_activites ad on ad.id = r.activite_declencheur_id
     where r.restaurant_id = v.restaurant_id
    ),
    '[]'::jsonb
  );
end;
$fn$;

-- ============================================================================
-- RPC : enregistrer_suggestion_regle
-- Crée ou met à jour une règle. p_id = null → création.
-- ============================================================================
create or replace function public.enregistrer_suggestion_regle(
  p_id                      uuid,
  p_produit_declencheur_id  uuid,
  p_activite_declencheur_id uuid,
  p_produit_suggere_id      uuid,
  p_libelle                 text,
  p_commission_percent      numeric,
  p_commission_montant_cfa  int,
  p_priorite                int,
  p_actif                   bool
)
returns text
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v      public.utilisateurs%rowtype;
  v_id   uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if p_produit_declencheur_id is null and p_activite_declencheur_id is null then
    raise exception 'REGLE_DECLENCHEUR_VIDE';
  end if;

  if p_id is null then
    v_id := gen_random_uuid();
    insert into public.suggestion_regles (
      id, restaurant_id,
      produit_declencheur_id, activite_declencheur_id,
      produit_suggere_id, libelle,
      commission_percent, commission_montant_cfa,
      priorite, actif
    ) values (
      v_id, v.restaurant_id,
      p_produit_declencheur_id, p_activite_declencheur_id,
      p_produit_suggere_id,
      coalesce(p_libelle, ''),
      coalesce(p_commission_percent, 0),
      coalesce(p_commission_montant_cfa, 0),
      coalesce(p_priorite, 0),
      coalesce(p_actif, true)
    );
  else
    v_id := p_id;
    update public.suggestion_regles set
      produit_declencheur_id  = p_produit_declencheur_id,
      activite_declencheur_id = p_activite_declencheur_id,
      produit_suggere_id      = p_produit_suggere_id,
      libelle                 = coalesce(p_libelle, ''),
      commission_percent      = coalesce(p_commission_percent, 0),
      commission_montant_cfa  = coalesce(p_commission_montant_cfa, 0),
      priorite                = coalesce(p_priorite, 0),
      actif                   = coalesce(p_actif, true)
    where id = v_id
      and restaurant_id = v.restaurant_id;

    if not found then
      raise exception 'REGLE_INTROUVABLE';
    end if;
  end if;

  return v_id::text;
end;
$fn$;

-- ============================================================================
-- RPC : supprimer_suggestion_regle
-- Désactive la règle (soft delete).
-- ============================================================================
create or replace function public.supprimer_suggestion_regle(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  update public.suggestion_regles
  set actif = false
  where id = p_id
    and restaurant_id = v.restaurant_id;

  if not found then
    raise exception 'REGLE_INTROUVABLE';
  end if;
end;
$fn$;

-- ============================================================================
-- RPC : stats_suggestions_manager
-- Résumé : ventes générées par suggestion, commissions attribuées,
--          top performers (par employé, 30 derniers jours).
-- ============================================================================
create or replace function public.stats_suggestions_manager()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v          public.utilisateurs%rowtype;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  with
  attributions as (
    select
      sa.suggere_par_id,
      u.prenom || ' ' || u.nom as employe_nom,
      sa.commission_montant_cfa,
      sa.commission_creditee,
      -- montant de la ligne vendue
      coalesce(
        (select sum(lc.prix_unitaire_cfa * lc.quantite)
         from public.lignes_commande lc
         where lc.commande_id = sa.commande_id
           and lc.produit_id  = sa.produit_id),
        0
      )::int as montant_vente_cfa
    from public.suggestion_attributions sa
    join public.utilisateurs u on u.id = sa.suggere_par_id
    where sa.restaurant_id = v.restaurant_id
      and sa.cree_le > now() - interval '30 days'
  ),
  totaux as (
    select
      count(*)::int                                     as nb_suggestions,
      coalesce(sum(montant_vente_cfa), 0)::int          as total_ventes_cfa,
      coalesce(sum(commission_montant_cfa), 0)::int      as total_commissions_cfa,
      coalesce(sum(case when commission_creditee then commission_montant_cfa else 0 end), 0)::int
                                                        as commissions_creditees_cfa
    from attributions
  ),
  top as (
    select
      suggere_par_id::text   as employe_id,
      employe_nom,
      count(*)::int          as nb_ventes,
      coalesce(sum(montant_vente_cfa), 0)::int    as ventes_cfa,
      coalesce(sum(commission_montant_cfa), 0)::int as commissions_cfa
    from attributions
    group by suggere_par_id, employe_nom
    order by ventes_cfa desc
    limit 10
  )
  select jsonb_build_object(
    'nb_suggestions',         t.nb_suggestions,
    'total_ventes_cfa',       t.total_ventes_cfa,
    'total_commissions_cfa',  t.total_commissions_cfa,
    'commissions_creditees_cfa', t.commissions_creditees_cfa,
    'top_performers',         coalesce(
      (select jsonb_agg(
         jsonb_build_object(
           'employe_id',    tp.employe_id,
           'employe_nom',   tp.employe_nom,
           'nb_ventes',     tp.nb_ventes,
           'ventes_cfa',    tp.ventes_cfa,
           'commissions_cfa', tp.commissions_cfa
         )
       ) from top tp),
      '[]'::jsonb
    )
  ) into v_resultat
  from totaux t;

  return v_resultat;
end;
$fn$;

-- ============================================================================
-- DROITS
-- ============================================================================
revoke execute on function public.lister_suggestion_regles()
  from public, anon;
grant  execute on function public.lister_suggestion_regles()
  to authenticated;

revoke execute on function public.enregistrer_suggestion_regle(uuid, uuid, uuid, uuid, text, numeric, int, int, bool)
  from public, anon;
grant  execute on function public.enregistrer_suggestion_regle(uuid, uuid, uuid, uuid, text, numeric, int, int, bool)
  to authenticated;

revoke execute on function public.supprimer_suggestion_regle(uuid)
  from public, anon;
grant  execute on function public.supprimer_suggestion_regle(uuid)
  to authenticated;

revoke execute on function public.stats_suggestions_manager()
  from public, anon;
grant  execute on function public.stats_suggestions_manager()
  to authenticated;

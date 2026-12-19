-- 083 - Récapitulatif de paie des serveuses (manager, admin)
--
-- Pour chaque serveuse et chaque semaine (lundi -> dimanche, heure de Lomé) :
--   * ce qu'elle a gagné : pourboires (pourboire_transactions, migration 081)
--     et commissions du Menu Top (wallet_transactions, migration 072/079),
--     ajustements compris ;
--   * ce qui lui a été remis cette semaine-là ;
--   * ce qui reste à lui payer (à la fin de la semaine et aujourd'hui).
--
-- Aucune nouvelle table : le récapitulatif lit les deux portefeuilles existants.
--   * Remise du pourboire  = ligne 'paiement' négative dans pourboire_transactions
--     (même écriture que payer_pourboire, migration 081).
--   * Remise des commissions = ligne 'retrait' négative dans wallet_transactions
--     (type prévu dès la migration 072 mais jamais utilisé jusqu'ici).
--   Ainsi le portefeuille de la serveuse (onglets Wallet et Pourboire) baisse
--   d'autant quand le manager la paie.
--
-- RPC :
--   * paie_serveuses(p_semaine date default null) : récapitulatif de la semaine
--     qui contient p_semaine (semaine en cours si null) + totaux des 8 dernières
--     semaines pour la navigation.
--   * payer_paie(p_utilisateur_id, p_pourboire, p_commission) : enregistre ce
--     que le manager remet en main propre (l'un, l'autre ou les deux). Refus si
--     un montant dépasse ce qui reste dû (SOLDE_INSUFFISANT).
--
-- Uniquement des SELECT et des INSERT (compatible safeupdate).

-- ============================================================================
-- paie_serveuses
-- ============================================================================
create or replace function public.paie_serveuses(p_semaine date default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v           public.utilisateurs%rowtype;
  v_aujourdhui date := (now() at time zone 'Africa/Lome')::date;
  v_lundi     date;
  v_debut     timestamptz;
  v_fin       timestamptz;
  v_resultat  jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  v_lundi := date_trunc('week', coalesce(p_semaine, v_aujourdhui)::timestamp)::date;
  v_debut := v_lundi::timestamp at time zone 'Africa/Lome';
  v_fin   := (v_lundi + 7)::timestamp at time zone 'Africa/Lome';

  with serveuses as (
    select u.id,
           coalesce(nullif(trim(concat_ws(' ', u.prenom, u.nom_famille)), ''), u.nom) as nom,
           coalesce(u.actif, true) as actif
    from public.utilisateurs u
    where u.restaurant_id = v.restaurant_id
      and u.role::text = 'serveuse'
  ),
  -- Tous les mouvements des deux portefeuilles, ramenés à une même forme.
  mvt as (
    select t.utilisateur_id, 'pourboire'::text as source,
           case when t.type in ('pourboire', 'annulation') then 'gain'
                when t.type = 'paiement' then 'remise'
                else 'ajustement' end as nature,
           t.montant_cfa, t.nb_produits, t.cree_le
    from public.pourboire_transactions t
    join serveuses s on s.id = t.utilisateur_id
    where t.restaurant_id = v.restaurant_id
    union all
    select w.utilisateur_id, 'commission'::text,
           case when w.type in ('commission', 'extourne') then 'gain'
                when w.type = 'retrait' then 'remise'
                else 'ajustement' end,
           w.montant_cfa,
           case w.type when 'commission' then 1 when 'extourne' then -1 else 0 end,
           w.cree_le
    from public.wallet_transactions w
    join serveuses s on s.id = w.utilisateur_id
    where w.restaurant_id = v.restaurant_id
  ),
  par_serveuse as (
    select
      s.id, s.nom, s.actif,
      coalesce(sum(m.montant_cfa) filter (where m.source = 'pourboire' and m.nature = 'gain'
                 and m.cree_le >= v_debut and m.cree_le < v_fin), 0)::int as pourboires_cfa,
      coalesce(sum(m.nb_produits) filter (where m.source = 'pourboire' and m.nature = 'gain'
                 and m.cree_le >= v_debut and m.cree_le < v_fin), 0)::int as produits,
      coalesce(sum(m.montant_cfa) filter (where m.source = 'commission' and m.nature = 'gain'
                 and m.cree_le >= v_debut and m.cree_le < v_fin), 0)::int as commissions_cfa,
      coalesce(sum(m.nb_produits) filter (where m.source = 'commission' and m.nature = 'gain'
                 and m.cree_le >= v_debut and m.cree_le < v_fin), 0)::int as nb_commissions,
      coalesce(sum(m.montant_cfa) filter (where m.nature = 'ajustement'
                 and m.cree_le >= v_debut and m.cree_le < v_fin), 0)::int as ajustements_cfa,
      coalesce(-sum(m.montant_cfa) filter (where m.source = 'pourboire' and m.nature = 'remise'
                 and m.cree_le >= v_debut and m.cree_le < v_fin), 0)::int as remis_pourboire_cfa,
      coalesce(-sum(m.montant_cfa) filter (where m.source = 'commission' and m.nature = 'remise'
                 and m.cree_le >= v_debut and m.cree_le < v_fin), 0)::int as remis_commission_cfa,
      coalesce(sum(m.montant_cfa) filter (where m.cree_le < v_fin), 0)::int as reste_fin_semaine_cfa,
      coalesce(sum(m.montant_cfa) filter (where m.source = 'pourboire'), 0)::int as solde_pourboire_cfa,
      coalesce(sum(m.montant_cfa) filter (where m.source = 'commission'), 0)::int as solde_commission_cfa,
      max(m.cree_le) filter (where m.nature = 'remise') as dernier_paiement_le,
      count(m.*) as nb_mvt
    from serveuses s
    left join mvt m on m.utilisateur_id = s.id
    group by s.id, s.nom, s.actif
  ),
  lignes as (
    select p.*,
           (p.pourboires_cfa + p.commissions_cfa + p.ajustements_cfa) as du_semaine_cfa,
           (p.remis_pourboire_cfa + p.remis_commission_cfa) as remis_semaine_cfa,
           (p.solde_pourboire_cfa + p.solde_commission_cfa) as reste_a_payer_cfa
    from par_serveuse p
    where p.actif or p.nb_mvt > 0
  ),
  -- Totaux d'équipe des 8 dernières semaines (navigation)
  semaines as (
    select gs::date as lundi
    from generate_series(
      date_trunc('week', v_aujourdhui::timestamp) - interval '7 weeks',
      date_trunc('week', v_aujourdhui::timestamp),
      interval '1 week') gs
  ),
  hist as (
    select se.lundi,
           coalesce(sum(m.montant_cfa) filter (where m.nature in ('gain', 'ajustement')), 0)::int as du_cfa,
           coalesce(-sum(m.montant_cfa) filter (where m.nature = 'remise'), 0)::int as remis_cfa
    from semaines se
    left join mvt m
      on m.cree_le >= (se.lundi::timestamp at time zone 'Africa/Lome')
     and m.cree_le <  ((se.lundi + 7)::timestamp at time zone 'Africa/Lome')
    group by se.lundi
  )
  select jsonb_build_object(
    'semaine', jsonb_build_object(
      'debut', to_char(v_lundi, 'YYYY-MM-DD'),
      'fin', to_char(v_lundi + 6, 'YYYY-MM-DD'),
      'en_cours', v_lundi = date_trunc('week', v_aujourdhui::timestamp)::date
    ),
    'totaux', (
      select jsonb_build_object(
        'pourboires_cfa', coalesce(sum(l.pourboires_cfa), 0)::int,
        'commissions_cfa', coalesce(sum(l.commissions_cfa), 0)::int,
        'ajustements_cfa', coalesce(sum(l.ajustements_cfa), 0)::int,
        'du_semaine_cfa', coalesce(sum(l.du_semaine_cfa), 0)::int,
        'remis_semaine_cfa', coalesce(sum(l.remis_semaine_cfa), 0)::int,
        'reste_fin_semaine_cfa', coalesce(sum(l.reste_fin_semaine_cfa), 0)::int,
        'reste_a_payer_cfa', coalesce(sum(l.reste_a_payer_cfa), 0)::int
      ) from lignes l
    ),
    'serveuses', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', l.id::text,
        'nom', l.nom,
        'actif', l.actif,
        'pourboires_cfa', l.pourboires_cfa,
        'produits', l.produits,
        'commissions_cfa', l.commissions_cfa,
        'nb_commissions', l.nb_commissions,
        'ajustements_cfa', l.ajustements_cfa,
        'du_semaine_cfa', l.du_semaine_cfa,
        'remis_pourboire_cfa', l.remis_pourboire_cfa,
        'remis_commission_cfa', l.remis_commission_cfa,
        'remis_semaine_cfa', l.remis_semaine_cfa,
        'reste_fin_semaine_cfa', l.reste_fin_semaine_cfa,
        'solde_pourboire_cfa', l.solde_pourboire_cfa,
        'solde_commission_cfa', l.solde_commission_cfa,
        'reste_a_payer_cfa', l.reste_a_payer_cfa,
        'dernier_paiement_le', to_char(l.dernier_paiement_le at time zone 'UTC',
                                       'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by l.nom)
      from lignes l
    ), '[]'::jsonb),
    'historique', coalesce((
      select jsonb_agg(jsonb_build_object(
        'debut', to_char(h.lundi, 'YYYY-MM-DD'),
        'du_cfa', h.du_cfa,
        'remis_cfa', h.remis_cfa
      ) order by h.lundi desc)
      from hist h
    ), '[]'::jsonb)
  ) into v_resultat;

  return v_resultat;
end;
$fn$;

revoke execute on function public.paie_serveuses(date) from public, anon;
grant  execute on function public.paie_serveuses(date) to authenticated;

-- ============================================================================
-- payer_paie
-- ============================================================================
create or replace function public.payer_paie(
  p_utilisateur_id uuid,
  p_pourboire      int default 0,
  p_commission     int default 0
)
returns jsonb
language plpgsql security definer set search_path = public
as $fn$
declare
  v            public.utilisateurs%rowtype;
  v_pourboire  int := coalesce(p_pourboire, 0);
  v_commission int := coalesce(p_commission, 0);
  v_solde_p    int;
  v_solde_c    int;
  v_par        text;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if v_pourboire < 0 or v_commission < 0 or v_pourboire + v_commission <= 0 then
    raise exception 'MONTANT_INVALIDE';
  end if;
  if not exists (select 1 from public.utilisateurs u
                 where u.id = p_utilisateur_id and u.restaurant_id = v.restaurant_id
                   and u.role::text = 'serveuse') then
    raise exception 'UTILISATEUR_INTROUVABLE';
  end if;

  -- Même verrou que payer_pourboire (081) : pas de double remise simultanée.
  perform pg_advisory_xact_lock(hashtext('pourboire:' || p_utilisateur_id::text));
  perform pg_advisory_xact_lock(hashtext('wallet:' || p_utilisateur_id::text));

  select coalesce(sum(t.montant_cfa), 0)::int into v_solde_p
  from public.pourboire_transactions t
  where t.utilisateur_id = p_utilisateur_id and t.restaurant_id = v.restaurant_id;

  select coalesce(sum(w.montant_cfa), 0)::int into v_solde_c
  from public.wallet_transactions w
  where w.utilisateur_id = p_utilisateur_id and w.restaurant_id = v.restaurant_id;

  if v_pourboire > v_solde_p or v_commission > v_solde_c then
    raise exception 'SOLDE_INSUFFISANT';
  end if;

  v_par := coalesce(nullif(trim(coalesce(v.prenom, '')), ''), v.nom);

  if v_pourboire > 0 then
    insert into public.pourboire_transactions
      (utilisateur_id, restaurant_id, type, montant_cfa, description, cree_par_id)
    values (p_utilisateur_id, v.restaurant_id, 'paiement', -v_pourboire,
            'Pourboire remis par ' || v_par, v.id);
  end if;

  if v_commission > 0 then
    insert into public.wallet_transactions
      (utilisateur_id, restaurant_id, type, montant_cfa, description)
    values (p_utilisateur_id, v.restaurant_id, 'retrait', -v_commission,
            'Commissions remises par ' || v_par);
  end if;

  return jsonb_build_object(
    'solde_pourboire_cfa', v_solde_p - v_pourboire,
    'solde_commission_cfa', v_solde_c - v_commission,
    'reste_a_payer_cfa', (v_solde_p - v_pourboire) + (v_solde_c - v_commission)
  );
end;
$fn$;

revoke execute on function public.payer_paie(uuid, int, int) from public, anon;
grant  execute on function public.payer_paie(uuid, int, int) to authenticated;

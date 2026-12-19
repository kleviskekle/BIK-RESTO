-- 082 - Pourboire : palier journalier
-- ---------------------------------------------------------------------------
-- Au-delà d'un nombre de produits vendus dans la journée (30 par défaut), chaque
-- produit rapporte un montant plus élevé (25 FCFA par défaut) au lieu du montant
-- de base (15 FCFA). Seuil et montant au-delà réglables par le manager ;
-- palier 0 = pas de palier.
--
-- Calcul à l'encaissement d'une commande : produits déjà crédités aujourd'hui
-- (fuseau Africa/Lome, net des annulations) + produits de la commande ; ceux
-- qui restent sous le seuil au montant de base, les autres au montant au-delà.
-- Une commande à cheval sur le seuil est donc payée en partie à chaque taux.
-- Les crédits déjà faits ne sont pas recalculés. Une annulation retire
-- exactement ce qui avait été crédité.
-- Verrou par serveuse pour que deux encaissements simultanés ne passent pas
-- tous les deux sous le seuil.
-- Prérequis : 081. Idempotente.
-- ---------------------------------------------------------------------------

alter table public.pourboire_parametres
  add column if not exists palier_produits int not null default 30,
  add column if not exists montant_au_dela_cfa int not null default 25;

do $$ begin
  alter table public.pourboire_parametres
    add constraint pourboire_parametres_palier_chk
    check (palier_produits between 0 and 1000 and montant_au_dela_cfa between 0 and 1000);
exception when duplicate_object then null; end $$;

create or replace function public.pourboire_synchroniser_commande(p_commande_id uuid)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  c          public.commandes%rowtype;
  v_role     text;
  v_unitaire int;
  v_palier   int;
  v_au_dela  int;
  v_nb       int;
  v_deja     int;
  v_base     int;
  v_haut     int;
  v_debut    timestamptz := date_trunc('day', now() at time zone 'Africa/Lome') at time zone 'Africa/Lome';
  v_credit   public.pourboire_transactions%rowtype;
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
         montant_unitaire_cfa, montant_cfa, description)
      values (v_credit.utilisateur_id, v_credit.restaurant_id, c.id, 'annulation',
              -v_credit.nb_produits, v_credit.montant_unitaire_cfa, -v_credit.montant_cfa,
              'Commande n°' || coalesce(c.numero::text, '?') || ' annulée')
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

  v_unitaire := public.pourboire_montant(c.restaurant_id);
  if v_unitaire <= 0 then
    return;
  end if;
  select coalesce((select pp.palier_produits from public.pourboire_parametres pp
                    where pp.restaurant_id = c.restaurant_id), 30),
         coalesce((select pp.montant_au_dela_cfa from public.pourboire_parametres pp
                    where pp.restaurant_id = c.restaurant_id), 25)
    into v_palier, v_au_dela;

  select coalesce(sum(lc.quantite), 0)::int into v_nb
  from public.lignes_commande lc
  where lc.commande_id = c.id
    and coalesce(lc.prix_unitaire_cfa, 0) > 0;
  if v_nb <= 0 then
    return;
  end if;

  -- Sérialise les crédits d'une même serveuse (calcul du palier)
  perform pg_advisory_xact_lock(hashtext('pourboire:' || c.cree_par_id::text));

  if v_palier > 0 then
    select coalesce(sum(t.nb_produits), 0)::int into v_deja
    from public.pourboire_transactions t
    where t.utilisateur_id = c.cree_par_id and t.restaurant_id = c.restaurant_id
      and t.type in ('pourboire', 'annulation') and t.cree_le >= v_debut;
    v_base := least(v_nb, greatest(v_palier - v_deja, 0));
  else
    v_base := v_nb;
  end if;
  v_haut := v_nb - v_base;

  insert into public.pourboire_transactions
    (utilisateur_id, restaurant_id, commande_id, type, nb_produits,
     montant_unitaire_cfa, montant_cfa, description)
  values (c.cree_par_id, c.restaurant_id, c.id, 'pourboire', v_nb, v_unitaire,
          v_base * v_unitaire + v_haut * v_au_dela,
          'Commande n°' || coalesce(c.numero::text, '?') || ' · ' || v_nb
            || ' produit' || case when v_nb > 1 then 's' else '' end
            || case when v_haut > 0 then ' (dont ' || v_haut || ' au palier)' else '' end)
  on conflict do nothing;
end;
$fn$;
revoke execute on function public.pourboire_synchroniser_commande(uuid) from public, anon, authenticated;

create or replace function public.mon_pourboire()
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v       public.utilisateurs%rowtype;
  v_debut timestamptz := date_trunc('day', now() at time zone 'Africa/Lome') at time zone 'Africa/Lome';
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin', 'brochettier']);

  return jsonb_build_object(
    'solde', coalesce((select sum(t.montant_cfa) from public.pourboire_transactions t
                       where t.utilisateur_id = v.id and t.restaurant_id = v.restaurant_id), 0)::int,
    'jour_cfa', coalesce((select sum(t.montant_cfa) from public.pourboire_transactions t
                          where t.utilisateur_id = v.id and t.restaurant_id = v.restaurant_id
                            and t.type in ('pourboire', 'annulation') and t.cree_le >= v_debut), 0)::int,
    'produits_jour', coalesce((select sum(t.nb_produits) from public.pourboire_transactions t
                               where t.utilisateur_id = v.id and t.restaurant_id = v.restaurant_id
                                 and t.type in ('pourboire', 'annulation') and t.cree_le >= v_debut), 0)::int,
    'montant_par_produit_cfa', public.pourboire_montant(v.restaurant_id),
    'palier_produits', coalesce((select pp.palier_produits from public.pourboire_parametres pp
                                 where pp.restaurant_id = v.restaurant_id), 30),
    'montant_au_dela_cfa', coalesce((select pp.montant_au_dela_cfa from public.pourboire_parametres pp
                                     where pp.restaurant_id = v.restaurant_id), 25),
    'transactions', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', t.id::text, 'type', t.type, 'montant_cfa', t.montant_cfa,
               'nb_produits', t.nb_produits, 'description', t.description,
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

create or replace function public.pourboires_equipe()
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v       public.utilisateurs%rowtype;
  v_debut timestamptz := date_trunc('day', now() at time zone 'Africa/Lome') at time zone 'Africa/Lome';
begin
  v := public.exiger_employe(array['manager', 'admin']);

  return jsonb_build_object(
    'montant_par_produit_cfa', public.pourboire_montant(v.restaurant_id),
    'palier_produits', coalesce((select pp.palier_produits from public.pourboire_parametres pp
                                 where pp.restaurant_id = v.restaurant_id), 30),
    'montant_au_dela_cfa', coalesce((select pp.montant_au_dela_cfa from public.pourboire_parametres pp
                                     where pp.restaurant_id = v.restaurant_id), 25),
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
          'semaine_cfa', coalesce(sum(t.montant_cfa) filter (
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

-- Réglages complets (montant de base, seuil du palier, montant au-delà).
-- enregistrer_montant_pourboire (081) reste disponible pour le montant seul.
create or replace function public.enregistrer_parametres_pourboire(
  p_montant int, p_palier int, p_montant_au_dela int)
returns void
language plpgsql security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if p_montant is null or p_montant < 0 or p_montant > 1000
     or p_palier is null or p_palier < 0 or p_palier > 1000
     or p_montant_au_dela is null or p_montant_au_dela < 0 or p_montant_au_dela > 1000 then
    raise exception 'MONTANT_INVALIDE';
  end if;
  insert into public.pourboire_parametres
    (restaurant_id, montant_par_produit_cfa, palier_produits, montant_au_dela_cfa, modifie_par_id, modifie_le)
  values (v.restaurant_id, p_montant, p_palier, p_montant_au_dela, v.id, now())
  on conflict (restaurant_id) do update
    set montant_par_produit_cfa = excluded.montant_par_produit_cfa,
        palier_produits = excluded.palier_produits,
        montant_au_dela_cfa = excluded.montant_au_dela_cfa,
        modifie_par_id = excluded.modifie_par_id,
        modifie_le = excluded.modifie_le;
end;
$fn$;
revoke execute on function public.enregistrer_parametres_pourboire(int, int, int) from public, anon;
grant  execute on function public.enregistrer_parametres_pourboire(int, int, int) to authenticated;

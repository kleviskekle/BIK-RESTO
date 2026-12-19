-- 083 - Pourboire : messages de félicitations (palier de ventes du jour)
-- ---------------------------------------------------------------------------
-- palier_ventes_cfa (25 000 F par défaut, 0 = pas de message) : l'app de la
-- serveuse la félicite chaque fois que ses ventes encaissées du jour passent
-- un multiple de ce montant (25 000, 50 000, 75 000...). mon_pourboire renvoie
-- aussi ventes_jour_cfa. Les messages eux-mêmes sont affichés par l'app
-- (une fois par palier et par jour, mémorisé sur l'appareil).
-- enregistrer_parametres_pourboire à 6 réglages ; la version à 5 (082) reste.
-- Prérequis : 082. Idempotente.
-- ---------------------------------------------------------------------------

alter table public.pourboire_parametres
  add column if not exists palier_ventes_cfa int not null default 25000;

do $$ begin
  alter table public.pourboire_parametres
    add constraint pourboire_parametres_ventes_chk
    check (palier_ventes_cfa between 0 and 10000000);
exception when duplicate_object then null; end $$;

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
    'eligible', v.role::text = 'serveuse',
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
    'seuil_prix_cfa', coalesce((select pp.seuil_prix_cfa from public.pourboire_parametres pp
                                where pp.restaurant_id = v.restaurant_id), 5000),
    'montant_produit_cher_cfa', coalesce((select pp.montant_produit_cher_cfa from public.pourboire_parametres pp
                                          where pp.restaurant_id = v.restaurant_id), 25),
    'palier_ventes_cfa', coalesce((select pp.palier_ventes_cfa from public.pourboire_parametres pp
                                   where pp.restaurant_id = v.restaurant_id), 25000),
    -- Ventes encaissées aujourd'hui (commandes créées par l'employé, non annulées)
    'ventes_jour_cfa', coalesce((select round(sum(c.total_cfa)) from public.commandes c
                                 where c.cree_par_id = v.id and c.restaurant_id = v.restaurant_id
                                   and c.statut <> 'annulee' and c.encaisse_le >= v_debut), 0)::int,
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
    'seuil_prix_cfa', coalesce((select pp.seuil_prix_cfa from public.pourboire_parametres pp
                                where pp.restaurant_id = v.restaurant_id), 5000),
    'montant_produit_cher_cfa', coalesce((select pp.montant_produit_cher_cfa from public.pourboire_parametres pp
                                          where pp.restaurant_id = v.restaurant_id), 25),
    'palier_ventes_cfa', coalesce((select pp.palier_ventes_cfa from public.pourboire_parametres pp
                                   where pp.restaurant_id = v.restaurant_id), 25000),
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

create or replace function public.enregistrer_parametres_pourboire(
  p_montant int, p_palier int, p_montant_au_dela int,
  p_seuil_prix int, p_montant_produit_cher int, p_palier_ventes int)
returns void
language plpgsql security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if p_palier_ventes is null or p_palier_ventes < 0 or p_palier_ventes > 10000000 then
    raise exception 'MONTANT_INVALIDE';
  end if;
  perform public.enregistrer_parametres_pourboire(
    p_montant, p_palier, p_montant_au_dela, p_seuil_prix, p_montant_produit_cher);
  update public.pourboire_parametres
     set palier_ventes_cfa = p_palier_ventes
   where restaurant_id = v.restaurant_id;
end;
$fn$;
revoke execute on function public.enregistrer_parametres_pourboire(int, int, int, int, int, int) from public, anon;
grant  execute on function public.enregistrer_parametres_pourboire(int, int, int, int, int, int) to authenticated;

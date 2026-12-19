-- 081 - Portefeuille « Pourboire » des serveuses
-- ---------------------------------------------------------------------------
-- Chaque produit vendu par une serveuse lui rapporte un pourboire fixe
-- (15 FCFA par défaut, réglable par le manager), sur un solde SÉPARÉ des
-- commissions du Menu Top (wallet_transactions n'est pas touché).
--
-- Règles :
--  * « Produit vendu » = quantité de chaque ligne d'une commande ENCAISSÉE
--    (statut 'payee' ou encaisse_le renseigné), non annulée, créée par un
--    employé de rôle 'serveuse'. Les articles offerts (prix 0) ne comptent pas.
--  * Crédit automatique à l'encaissement, une seule fois par commande, au
--    montant en vigueur à ce moment-là (figé sur la transaction).
--  * Commande annulée après crédit -> le pourboire est retiré (annulation).
--  * Le manager peut marquer un pourboire comme payé (remis en main propre),
--    ce qui diminue le solde de la serveuse.
--  * Pas de rattrapage : seules les commandes encaissées après l'application
--    de cette migration sont créditées.
--
-- Technique : trigger CONTRAINT DIFFÉRÉ (exécuté au COMMIT) sur commandes, pour
-- voir les lignes même quand la commande est insérée déjà payée
-- (vente_directe_express insère la commande avant ses lignes). Il ne bloque
-- jamais une commande : toute erreur est convertie en avertissement.
-- Aucun UPDATE/DELETE (compatible safeupdate).
-- Prérequis : migrations 001-080. Idempotente.
-- ---------------------------------------------------------------------------

-- ============================================================================
-- 1. SCHÉMA
-- ============================================================================

create table if not exists public.pourboire_parametres (
  restaurant_id            uuid primary key references public.restaurants(id) on delete cascade,
  montant_par_produit_cfa  int  not null default 15
                             check (montant_par_produit_cfa between 0 and 1000),
  modifie_par_id           uuid references public.utilisateurs(id),
  modifie_le               timestamptz not null default now()
);
alter table public.pourboire_parametres enable row level security;

create table if not exists public.pourboire_transactions (
  id                    uuid primary key default gen_random_uuid(),
  utilisateur_id        uuid not null references public.utilisateurs(id),
  restaurant_id         uuid not null references public.restaurants(id) on delete cascade,
  commande_id           uuid references public.commandes(id) on delete set null,
  type                  text not null
                          check (type in ('pourboire', 'annulation', 'paiement', 'ajustement')),
  nb_produits           int  not null default 0,
  montant_unitaire_cfa  int  not null default 0,
  montant_cfa           int  not null,  -- positif = crédit, négatif = débit
  description           text not null default '',
  cree_par_id           uuid references public.utilisateurs(id),
  cree_le               timestamptz not null default now()
);
alter table public.pourboire_transactions enable row level security;

create index if not exists idx_pourboire_tx_utilisateur
  on public.pourboire_transactions(utilisateur_id, restaurant_id, cree_le desc);
create index if not exists idx_pourboire_tx_resto
  on public.pourboire_transactions(restaurant_id, cree_le desc);
-- Un seul crédit et une seule annulation par commande (idempotence)
create unique index if not exists uq_pourboire_tx_commande_type
  on public.pourboire_transactions(commande_id, type)
  where commande_id is not null and type in ('pourboire', 'annulation');

-- ============================================================================
-- 2. HELPERS (non exposés)
-- ============================================================================

-- Montant par produit en vigueur (15 F si aucun réglage)
create or replace function public.pourboire_montant(p_restaurant uuid)
returns int
language sql stable security definer set search_path = public
as $fn$
  select coalesce(
    (select pp.montant_par_produit_cfa from public.pourboire_parametres pp
      where pp.restaurant_id = p_restaurant),
    15);
$fn$;
revoke execute on function public.pourboire_montant(uuid) from public, anon, authenticated;

-- Met le pourboire d'une commande en accord avec son état (idempotent) :
-- encaissée et non annulée -> crédit ; annulée après crédit -> annulation.
create or replace function public.pourboire_synchroniser_commande(p_commande_id uuid)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  c          public.commandes%rowtype;
  v_role     text;
  v_unitaire int;
  v_nb       int;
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
    return;  -- pas encore encaissée
  end if;

  select u.role::text into v_role from public.utilisateurs u where u.id = c.cree_par_id;
  if v_role is distinct from 'serveuse' then
    return;
  end if;

  v_unitaire := public.pourboire_montant(c.restaurant_id);
  if v_unitaire <= 0 then
    return;  -- pourboire désactivé (montant 0)
  end if;

  select coalesce(sum(lc.quantite), 0)::int into v_nb
  from public.lignes_commande lc
  where lc.commande_id = c.id
    and coalesce(lc.prix_unitaire_cfa, 0) > 0;
  if v_nb <= 0 then
    return;
  end if;

  insert into public.pourboire_transactions
    (utilisateur_id, restaurant_id, commande_id, type, nb_produits,
     montant_unitaire_cfa, montant_cfa, description)
  values (c.cree_par_id, c.restaurant_id, c.id, 'pourboire', v_nb, v_unitaire,
          v_nb * v_unitaire,
          'Commande n°' || coalesce(c.numero::text, '?') || ' · ' || v_nb
            || ' produit' || case when v_nb > 1 then 's' else '' end)
  on conflict do nothing;
end;
$fn$;
revoke execute on function public.pourboire_synchroniser_commande(uuid) from public, anon, authenticated;

-- ============================================================================
-- 3. TRIGGER (différé au COMMIT, ne bloque jamais une commande)
-- ============================================================================

create or replace function public.trg_pourboire_commande()
returns trigger
language plpgsql security definer set search_path = public
as $fn$
begin
  perform public.pourboire_synchroniser_commande(new.id);
  return null;
exception when others then
  raise warning 'trg_pourboire_commande %: %', new.id, sqlerrm;
  return null;
end;
$fn$;

drop trigger if exists trg_pourboire_commande on public.commandes;
create constraint trigger trg_pourboire_commande
  after insert or update of statut, encaisse_le on public.commandes
  deferrable initially deferred
  for each row execute function public.trg_pourboire_commande();

-- ============================================================================
-- 4. RPC SERVEUSE : mon_pourboire
-- ============================================================================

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

-- ============================================================================
-- 5. RPC MANAGER : pourboires_equipe, régler le montant, marquer payé
-- ============================================================================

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

create or replace function public.enregistrer_montant_pourboire(p_montant int)
returns void
language plpgsql security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if p_montant is null or p_montant < 0 or p_montant > 1000 then
    raise exception 'MONTANT_INVALIDE';
  end if;
  insert into public.pourboire_parametres (restaurant_id, montant_par_produit_cfa, modifie_par_id, modifie_le)
  values (v.restaurant_id, p_montant, v.id, now())
  on conflict (restaurant_id) do update
    set montant_par_produit_cfa = excluded.montant_par_produit_cfa,
        modifie_par_id = excluded.modifie_par_id,
        modifie_le = excluded.modifie_le;
end;
$fn$;
revoke execute on function public.enregistrer_montant_pourboire(int) from public, anon;
grant  execute on function public.enregistrer_montant_pourboire(int) to authenticated;

-- Le manager remet le pourboire à la serveuse : débit du solde (renvoie le
-- nouveau solde). Refusé si le montant dépasse le solde.
create or replace function public.payer_pourboire(p_utilisateur_id uuid, p_montant int)
returns int
language plpgsql security definer set search_path = public
as $fn$
declare
  v       public.utilisateurs%rowtype;
  v_solde int;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if p_montant is null or p_montant <= 0 then
    raise exception 'MONTANT_INVALIDE';
  end if;
  if not exists (select 1 from public.utilisateurs u
                 where u.id = p_utilisateur_id and u.restaurant_id = v.restaurant_id
                   and u.role::text = 'serveuse') then
    raise exception 'UTILISATEUR_INTROUVABLE';
  end if;

  -- Sérialise les paiements d'une même serveuse
  perform pg_advisory_xact_lock(hashtext('pourboire:' || p_utilisateur_id::text));
  select coalesce(sum(t.montant_cfa), 0)::int into v_solde
  from public.pourboire_transactions t
  where t.utilisateur_id = p_utilisateur_id and t.restaurant_id = v.restaurant_id;
  if p_montant > v_solde then
    raise exception 'SOLDE_INSUFFISANT';
  end if;

  insert into public.pourboire_transactions
    (utilisateur_id, restaurant_id, type, montant_cfa, description, cree_par_id)
  values (p_utilisateur_id, v.restaurant_id, 'paiement', -p_montant,
          'Pourboire remis par ' || coalesce(nullif(v.prenom, ''), v.nom), v.id);
  return v_solde - p_montant;
end;
$fn$;
revoke execute on function public.payer_pourboire(uuid, int) from public, anon;
grant  execute on function public.payer_pourboire(uuid, int) to authenticated;

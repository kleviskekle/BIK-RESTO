-- 072 - Suggestions intelligentes de produits connexes + Wallet de commissions
-- Nouvelles tables : suggestion_regles, suggestion_attributions, wallet_transactions
-- Nouvelles RPC   : suggestion_produits, enregistrer_suggestion,
--                   crediter_commissions, mon_wallet
-- Prerequis : migrations 001-071. Ne modifie aucune table existante.
-- -----------------------------------------------------------------------------

-- ============================================================================
-- TABLES
-- ============================================================================

-- Règles d'association configurées par le manager.
-- Un déclencheur est un produit précis OU une catégorie entière (ou les deux).
create table if not exists public.suggestion_regles (
  id                     uuid primary key default gen_random_uuid(),
  restaurant_id          uuid not null references public.restaurants(id) on delete cascade,
  produit_declencheur_id uuid references public.produits(id)     on delete cascade,
  activite_declencheur_id uuid references public.me_activites(id) on delete cascade,
  produit_suggere_id     uuid not null references public.produits(id) on delete cascade,
  libelle                text not null default '',
  commission_percent     numeric(5,2) not null default 0
                           check (commission_percent >= 0 and commission_percent <= 100),
  -- Si > 0, prime sur commission_percent (montant fixe en FCFA)
  commission_montant_cfa int  not null default 0
                           check (commission_montant_cfa >= 0),
  priorite               int  not null default 0,
  actif                  bool not null default true,
  cree_le                timestamptz not null default now(),
  constraint suggestion_declencheur_non_vide
    check (produit_declencheur_id is not null or activite_declencheur_id is not null)
);

create index if not exists idx_suggestion_regles_restaurant
  on public.suggestion_regles(restaurant_id) where actif = true;

-- Traçabilité : article ajouté via suggestion, lié à une commande réelle.
-- Créé après creer_commande. Idempotent via UNIQUE.
create table if not exists public.suggestion_attributions (
  id                     uuid primary key default gen_random_uuid(),
  commande_id            uuid not null references public.commandes(id) on delete cascade,
  produit_id             uuid not null references public.produits(id),
  regle_id               uuid references public.suggestion_regles(id) on delete set null,
  suggere_par_id         uuid not null references public.utilisateurs(id),
  restaurant_id          uuid not null,
  commission_percent     numeric(5,2) not null default 0,
  commission_montant_cfa int not null default 0,  -- montant à créditer, calculé à l'enregistrement
  commission_creditee    bool not null default false,
  cree_le                timestamptz not null default now(),
  unique (commande_id, produit_id, suggere_par_id)
);

create index if not exists idx_suggestion_attributions_commande
  on public.suggestion_attributions(commande_id);
create index if not exists idx_suggestion_attributions_uncredited
  on public.suggestion_attributions(suggere_par_id)
  where commission_creditee = false and commission_montant_cfa > 0;

-- Historique des crédits / débits du wallet personnel.
create table if not exists public.wallet_transactions (
  id             uuid primary key default gen_random_uuid(),
  utilisateur_id uuid not null references public.utilisateurs(id),
  restaurant_id  uuid not null,
  commande_id    uuid references public.commandes(id) on delete set null,
  attribution_id uuid references public.suggestion_attributions(id) on delete set null,
  type           text not null default 'commission'
                   check (type in ('commission', 'retrait', 'ajustement')),
  montant_cfa    int  not null,  -- positif = crédit, négatif = débit
  description    text not null default '',
  cree_le        timestamptz not null default now()
);

create index if not exists idx_wallet_transactions_utilisateur
  on public.wallet_transactions(utilisateur_id, restaurant_id, cree_le desc);

-- ============================================================================
-- RPC : suggestion_produits
-- Renvoie la meilleure suggestion pour le panier en cours (1 article max).
-- Priorité : règles explicites > fréquence historique 90 j.
-- p_produit_ids : tableau JSON des UUIDs produits déjà dans le panier.
-- ============================================================================
create or replace function public.suggestion_produits(p_produit_ids jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v              public.utilisateurs%rowtype;
  v_ids          uuid[];
  v_resultat     jsonb;
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin', 'brochettier']);

  -- Panier vide : pas de suggestion
  if p_produit_ids is null or jsonb_array_length(p_produit_ids) = 0 then
    return null;
  end if;

  v_ids := array(select jsonb_array_elements_text(p_produit_ids)::uuid);

  with
  -- Produits candidats : en vente, disponibles, pas déjà dans le panier
  candidats as (
    select p.id, p.nom, round(p.prix_vente_cfa)::int as prix,
           a.id as activite_id, a.nom as activite_nom, p.image_url
    from public.produits p
    join public.me_activites a on a.id = p.activite_id
    where a.restaurant_id = v.restaurant_id
      and coalesce(p.en_vente, true)
      and p.id <> all(v_ids)
      and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) > 0)
  ),
  -- Source 1 : règles configurées par le manager (priorité max)
  regle_top as (
    select
      c.id, c.nom, c.prix, c.activite_id, c.activite_nom, c.image_url,
      coalesce(nullif(r.libelle, ''), 'Proposé avec votre commande') as raison_label,
      'regle'::text as source,
      r.id as regle_id,
      r.commission_percent,
      case when r.commission_montant_cfa > 0 then r.commission_montant_cfa
           else round(c.prix * r.commission_percent / 100)::int
      end as commission_montant_cfa
    from public.suggestion_regles r
    join candidats c on c.id = r.produit_suggere_id
    where r.restaurant_id = v.restaurant_id
      and r.actif = true
      and (
        r.produit_declencheur_id = any(v_ids)
        or r.activite_declencheur_id in (
          select p2.activite_id from public.produits p2 where p2.id = any(v_ids)
        )
      )
    order by r.priorite desc, r.commission_percent desc, r.commission_montant_cfa desc
    limit 1
  ),
  -- Source 2 : fréquence historique (commandes des 90 derniers jours)
  freq_top as (
    select
      c.id, c.nom, c.prix, c.activite_id, c.activite_nom, c.image_url,
      'Souvent commandé ensemble' as raison_label,
      'frequence'::text as source,
      null::uuid as regle_id,
      0::numeric(5,2) as commission_percent,
      0 as commission_montant_cfa
    from (
      select lc2.produit_id, count(distinct lc1.commande_id) as freq
      from public.lignes_commande lc1
      join public.lignes_commande lc2
        on lc1.commande_id = lc2.commande_id
        and lc1.produit_id <> lc2.produit_id
      join public.commandes cmd on cmd.id = lc1.commande_id
      where lc1.produit_id = any(v_ids)
        and lc2.produit_id <> all(v_ids)
        and cmd.restaurant_id = v.restaurant_id
        and cmd.statut <> 'annulee'
        and cmd.created_at > now() - interval '90 days'
      group by lc2.produit_id
      order by freq desc
      limit 1
    ) top_freq
    join candidats c on c.id = top_freq.produit_id
  )
  select coalesce(
    (select jsonb_build_object(
       'produit', jsonb_build_object(
         'id',           r.id::text,
         'nom',          r.nom,
         'prix',         r.prix,
         'activite_id',  r.activite_id::text,
         'activite_nom', r.activite_nom,
         'image_url',    r.image_url
       ),
       'raison_label',          r.raison_label,
       'source',                r.source,
       'regle_id',              r.regle_id::text,
       'commission_percent',    r.commission_percent,
       'commission_montant_cfa', r.commission_montant_cfa
     )
     from regle_top r limit 1),
    (select jsonb_build_object(
       'produit', jsonb_build_object(
         'id',           f.id::text,
         'nom',          f.nom,
         'prix',         f.prix,
         'activite_id',  f.activite_id::text,
         'activite_nom', f.activite_nom,
         'image_url',    f.image_url
       ),
       'raison_label',          f.raison_label,
       'source',                f.source,
       'regle_id',              f.regle_id::text,
       'commission_percent',    f.commission_percent,
       'commission_montant_cfa', f.commission_montant_cfa
     )
     from freq_top f limit 1)
  ) into v_resultat;

  return v_resultat;
end;
$fn$;

-- ============================================================================
-- RPC : enregistrer_suggestion
-- Enregistre qu'un article a été ajouté via la suggestion (après creer_commande).
-- Idempotent : doublon ignoré silencieusement.
-- ============================================================================
create or replace function public.enregistrer_suggestion(
  p_commande_id          uuid,
  p_produit_id           uuid,
  p_regle_id             uuid,
  p_commission_percent   numeric,
  p_commission_montant_cfa int
)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_montant int;
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin', 'brochettier']);

  -- La commande doit appartenir à l'employé et à son restaurant
  if not exists (
    select 1 from public.commandes c
    where c.id = p_commande_id
      and c.cree_par_id = v.id
      and c.restaurant_id = v.restaurant_id
  ) then
    raise exception 'COMMANDE_INVALIDE';
  end if;

  -- Montant de commission : montant fixe si > 0, sinon % du total de la ligne
  if coalesce(p_commission_montant_cfa, 0) > 0 then
    v_montant := p_commission_montant_cfa;
  else
    select round(coalesce(sum(lc.prix_unitaire_cfa * lc.quantite), 0)
                 * coalesce(p_commission_percent, 0) / 100)::int
    into v_montant
    from public.lignes_commande lc
    where lc.commande_id = p_commande_id
      and lc.produit_id = p_produit_id;
    v_montant := coalesce(v_montant, 0);
  end if;

  insert into public.suggestion_attributions (
    commande_id, produit_id, regle_id, suggere_par_id, restaurant_id,
    commission_percent, commission_montant_cfa
  ) values (
    p_commande_id, p_produit_id, p_regle_id, v.id, v.restaurant_id,
    coalesce(p_commission_percent, 0), v_montant
  )
  on conflict (commande_id, produit_id, suggere_par_id) do nothing;
end;
$fn$;

-- ============================================================================
-- RPC : crediter_commissions
-- Crédite les commissions dues pour une commande encaissée/servie. Idempotent.
-- À appeler côté Flutter après encaissement confirmé.
-- ============================================================================
create or replace function public.crediter_commissions(p_commande_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  r record;
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin', 'brochettier']);

  -- Accepte seulement pour une commande de ce restaurant dans un état terminal
  if not exists (
    select 1 from public.commandes c
    where c.id = p_commande_id
      and c.restaurant_id = v.restaurant_id
      and c.statut in ('payee', 'servie', 'recuperee', 'encaissee')
  ) then
    return;  -- pas encore payée, on reviendra plus tard
  end if;

  for r in
    select sa.id, sa.suggere_par_id, sa.restaurant_id,
           sa.commission_montant_cfa,
           p.nom as produit_nom
    from public.suggestion_attributions sa
    join public.produits p on p.id = sa.produit_id
    where sa.commande_id = p_commande_id
      and sa.commission_creditee = false
      and sa.commission_montant_cfa > 0
  loop
    insert into public.wallet_transactions (
      utilisateur_id, restaurant_id, commande_id, attribution_id,
      type, montant_cfa, description
    ) values (
      r.suggere_par_id, r.restaurant_id, p_commande_id, r.id,
      'commission',
      r.commission_montant_cfa,
      'Commission — ' || r.produit_nom
    );

    update public.suggestion_attributions
    set commission_creditee = true
    where id = r.id;
  end loop;
end;
$fn$;

-- ============================================================================
-- RPC : mon_wallet
-- Renvoie le solde actuel et les 20 dernières transactions de l'employé.
-- ============================================================================
create or replace function public.mon_wallet()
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
  v := public.exiger_employe(array['serveuse', 'manager', 'admin', 'brochettier']);

  select jsonb_build_object(
    'solde', coalesce((
      select sum(wt.montant_cfa)
      from public.wallet_transactions wt
      where wt.utilisateur_id = v.id
        and wt.restaurant_id  = v.restaurant_id
    ), 0)::int,
    'transactions', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id',          wt.id::text,
          'type',        wt.type,
          'montant_cfa', wt.montant_cfa,
          'description', wt.description,
          'cree_le',     to_char(wt.cree_le at time zone 'UTC',
                                 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
          'commande_id', wt.commande_id::text
        ) order by wt.cree_le desc
      )
      from (
        select * from public.wallet_transactions
        where utilisateur_id = v.id
          and restaurant_id  = v.restaurant_id
        order by cree_le desc
        limit 20
      ) wt
    ), '[]'::jsonb)
  ) into v_resultat;

  return v_resultat;
end;
$fn$;

-- ============================================================================
-- DROITS
-- ============================================================================
revoke execute on function public.suggestion_produits(jsonb)
  from public, anon;
grant  execute on function public.suggestion_produits(jsonb)
  to authenticated;

revoke execute on function public.enregistrer_suggestion(uuid, uuid, uuid, numeric, int)
  from public, anon;
grant  execute on function public.enregistrer_suggestion(uuid, uuid, uuid, numeric, int)
  to authenticated;

revoke execute on function public.crediter_commissions(uuid)
  from public, anon;
grant  execute on function public.crediter_commissions(uuid)
  to authenticated;

revoke execute on function public.mon_wallet()
  from public, anon;
grant  execute on function public.mon_wallet()
  to authenticated;

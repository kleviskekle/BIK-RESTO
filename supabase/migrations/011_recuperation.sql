-- 011 - Recuperation des plats par la serveuse (glisser pour confirmer)
--       + tracabilite du delai "prete" -> "recuperee" pour le manager.
-- Prerequis : migrations 001 a 010. Relancable. Tout ou rien (transaction).
--
--   * Nouveau statut 'recuperee' (ajoute a la contrainte commandes_statut_check).
--   * prete_le : pose automatiquement quand la commande passe a 'prete'.
--   * recuperee_le / recuperee_par_id : poses par confirmer_recuperation.
--   * Une commande deja encaissee passe a 'payee' une fois recuperee
--     (meme regle que 'servie') ; l'horodatage garde la trace.

begin;

-- -----------------------------------------------------------------------------
-- 1. Statut et colonnes
-- -----------------------------------------------------------------------------
alter table public.commandes drop constraint if exists commandes_statut_check;
alter table public.commandes add constraint commandes_statut_check
  check ((statut)::text = any (array[
    'en_attente', 'en_cuisine', 'prete', 'recuperee', 'servie', 'payee', 'annulee'
  ]));

alter table public.commandes add column if not exists prete_le timestamptz;
alter table public.commandes add column if not exists recuperee_le timestamptz;
alter table public.commandes add column if not exists recuperee_par_id uuid
  references public.utilisateurs (id) on delete set null;

-- -----------------------------------------------------------------------------
-- 2. Horodatage automatique du passage a "prete"
-- -----------------------------------------------------------------------------
create or replace function public.horodater_statut_commande()
returns trigger
language plpgsql
as $fn$
begin
  if new.statut = 'prete' and old.statut is distinct from 'prete' then
    new.prete_le := now();
  elsif new.statut in ('en_attente', 'en_cuisine') then
    -- Retour en preparation (article ajoute, erreur corrigee) : on repart de zero.
    new.prete_le := null;
    new.recuperee_le := null;
    new.recuperee_par_id := null;
  end if;
  return new;
end;
$fn$;

drop trigger if exists trg_horodater_statut_commande on public.commandes;
create trigger trg_horodater_statut_commande
before update of statut on public.commandes
for each row execute function public.horodater_statut_commande();

-- -----------------------------------------------------------------------------
-- 3. Confirmation de recuperation (glisser vers la droite)
-- -----------------------------------------------------------------------------
create or replace function public.confirmer_recuperation(p_commande_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
  v_statut text;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;

  -- Une serveuse ne confirme que ses propres commandes.
  if v.role::text in ('serveuse', 'brochettier') and c.cree_par_id is distinct from v.id then
    raise exception 'ROLE_INTERDIT';
  end if;

  -- Deja recuperee : on renvoie l'etat (double glissement, reseau lent).
  if c.recuperee_le is not null then
    return jsonb_build_object('statut', c.statut, 'recuperee_le', c.recuperee_le);
  end if;

  if c.statut <> 'prete' then
    raise exception 'COMMANDE_PAS_PRETE';
  end if;

  v_statut := case when c.encaisse_le is not null then 'payee' else 'recuperee' end;

  update public.commandes
  set statut = v_statut, recuperee_le = now(), recuperee_par_id = v.id
  where id = p_commande_id
  returning * into c;

  return jsonb_build_object('statut', c.statut, 'recuperee_le', c.recuperee_le);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 4. Encaissement : 'recuperee' + encaissee -> 'payee' (comme 'servie')
-- -----------------------------------------------------------------------------
create or replace function public.encaisser_commande(p_commande_id uuid, p_mode_paiement text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
  v_statut text;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if p_mode_paiement is null or p_mode_paiement not in ('espece', 'carte', 'mobile_money') then
    raise exception 'MODE_PAIEMENT_INVALIDE';
  end if;

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if c.statut = 'annulee' then
    raise exception 'COMMANDE_ANNULEE';
  end if;
  if c.encaisse_le is not null or c.statut = 'payee' then
    raise exception 'DEJA_ENCAISSEE';
  end if;

  v_statut := case when c.statut in ('servie', 'recuperee') then 'payee' else c.statut end;

  update public.commandes
  set mode_paiement = p_mode_paiement,
      encaisse_le = now(),
      encaisse_par_id = v.id,
      statut = v_statut
  where id = p_commande_id;

  return jsonb_build_object('statut', v_statut);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 5. Modification (manager) : une commande deja recuperee / servie le reste
--    si rien n'est a preparer (version 005 + ce cas).
-- -----------------------------------------------------------------------------
create or replace function public.modifier_commande(p_commande_id uuid, p_lignes jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
  v_nb int;
  v_nb_valides int;
  v_rupture text;
  v_total numeric;
  v_tout_pret boolean;
  v_entame boolean;
  v_statut text;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if c.statut in ('annulee', 'payee') or c.encaisse_le is not null then
    raise exception 'COMMANDE_VERROUILLEE';
  end if;

  if p_lignes is null or jsonb_typeof(p_lignes) <> 'array' or jsonb_array_length(p_lignes) = 0 then
    raise exception 'PANIER_VIDE';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_lignes) as l(produit_id uuid, quantite int)
    where l.produit_id is null or l.quantite is null or l.quantite < 1 or l.quantite > 999
  ) then
    raise exception 'LIGNE_INVALIDE';
  end if;

  create temporary table if not exists tmp_modif (produit_id uuid primary key, quantite int) on commit drop;
  create temporary table if not exists tmp_ancien (produit_id uuid primary key, quantite int) on commit drop;
  truncate tmp_modif;
  truncate tmp_ancien;

  insert into tmp_modif (produit_id, quantite)
  select l.produit_id, sum(l.quantite)::int
  from jsonb_to_recordset(p_lignes) as l(produit_id uuid, quantite int)
  group by l.produit_id;

  insert into tmp_ancien (produit_id, quantite)
  select lc.produit_id, sum(lc.quantite)::int
  from public.lignes_commande lc
  where lc.commande_id = p_commande_id
  group by lc.produit_id;

  select count(*) into v_nb
  from tmp_modif t
  left join tmp_ancien o on o.produit_id = t.produit_id
  where t.quantite > coalesce(o.quantite, 0);

  perform 1
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where p.id in (
    select t.produit_id from tmp_modif t
    left join tmp_ancien o on o.produit_id = t.produit_id
    where t.quantite > coalesce(o.quantite, 0)
  )
  and a.restaurant_id = v.restaurant_id
  and coalesce(p.en_vente, true)
  and not p.archive
  for update of p;
  get diagnostics v_nb_valides = row_count;

  if v_nb_valides <> v_nb then
    raise exception 'PRODUIT_INDISPONIBLE';
  end if;

  select p.nom into v_rupture
  from tmp_modif t
  left join tmp_ancien o on o.produit_id = t.produit_id
  join public.produits p on p.id = t.produit_id
  where coalesce(p.suivi_stock, false)
  and t.quantite > coalesce(o.quantite, 0)
  and coalesce(p.stock_actuel, 0) < t.quantite - coalesce(o.quantite, 0)
  limit 1;
  if v_rupture is not null then
    raise exception 'STOCK_INSUFFISANT:%', v_rupture;
  end if;

  update public.produits p
  set stock_actuel = coalesce(p.stock_actuel, 0) - d.delta
  from (
    select coalesce(t.produit_id, o.produit_id) as produit_id,
           coalesce(t.quantite, 0) - coalesce(o.quantite, 0) as delta
    from tmp_modif t
    full join tmp_ancien o on o.produit_id = t.produit_id
  ) d
  where p.id = d.produit_id
  and d.delta <> 0
  and coalesce(p.suivi_stock, false);

  delete from public.lignes_commande lc
  where lc.commande_id = p_commande_id
  and lc.produit_id not in (select t.produit_id from tmp_modif t);

  update public.lignes_commande lc
  set quantite = t.quantite,
      statut_cuisine = case
        when t.quantite > o.quantite and a.poste_preparation <> 'aucun' then 'en_attente'
        else lc.statut_cuisine
      end
  from tmp_modif t
  join tmp_ancien o on o.produit_id = t.produit_id
  join public.produits p on p.id = t.produit_id
  join public.me_activites a on a.id = p.activite_id
  where lc.commande_id = p_commande_id
  and lc.produit_id = t.produit_id
  and t.quantite <> o.quantite;

  insert into public.lignes_commande (commande_id, produit_id, quantite, prix_unitaire_cfa, statut_cuisine)
  select p_commande_id, t.produit_id, t.quantite, p.prix_vente_cfa,
         case when a.poste_preparation = 'aucun' then 'prete' else 'en_attente' end
  from tmp_modif t
  join public.produits p on p.id = t.produit_id
  join public.me_activites a on a.id = p.activite_id
  where t.produit_id not in (select o.produit_id from tmp_ancien o);

  select coalesce(sum(lc.quantite * lc.prix_unitaire_cfa), 0),
         bool_and(lc.statut_cuisine = 'prete'),
         bool_or(lc.statut_cuisine <> 'en_attente')
  into v_total, v_tout_pret, v_entame
  from public.lignes_commande lc
  where lc.commande_id = p_commande_id;

  v_statut := case
    when v_tout_pret then (case when c.statut in ('servie', 'recuperee') then c.statut else 'prete' end)
    when v_entame then 'en_cuisine'
    else 'en_attente'
  end;

  update public.commandes
  set total_cfa = v_total, statut = v_statut
  where id = p_commande_id;

  return jsonb_build_object('statut', v_statut, 'total_cfa', round(v_total)::bigint);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 6. Commandes du jour de l'employe : + articles et horodatages
--    (l'ecran de verrouillage affiche le detail des plats prets)
-- -----------------------------------------------------------------------------
drop function if exists public.mes_commandes_du_jour();
create or replace function public.mes_commandes_du_jour()
returns table (
  id uuid,
  numero int,
  type_commande text,
  num_table text,
  statut text,
  total_cfa bigint,
  nb_articles int,
  created_at timestamptz,
  encaissee boolean,
  mode_paiement text,
  prete_le timestamptz,
  recuperee_le timestamptz,
  lignes jsonb
)
language plpgsql
stable
security definer
set search_path = public
as $fn$
#variable_conflict use_column
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  return query
  select c.id, c.numero, c.type_commande::text, c.num_table::text, c.statut::text,
         round(coalesce(c.total_cfa, 0))::bigint,
         coalesce((select sum(lc.quantite) from public.lignes_commande lc where lc.commande_id = c.id), 0)::int,
         c.created_at,
         (c.encaisse_le is not null or c.statut = 'payee'),
         c.mode_paiement::text,
         c.prete_le,
         c.recuperee_le,
         coalesce((
           select jsonb_agg(jsonb_build_object('produit', p.nom, 'quantite', lc.quantite) order by p.nom)
           from public.lignes_commande lc
           join public.produits p on p.id = lc.produit_id
           where lc.commande_id = c.id
         ), '[]'::jsonb)
  from public.commandes c
  where c.cree_par_id = v.id
  and c.created_at >= date_trunc('day', now())
  order by c.created_at desc;
end;
$fn$;

revoke execute on function public.mes_commandes_du_jour() from public, anon;
grant execute on function public.mes_commandes_du_jour() to authenticated;

-- -----------------------------------------------------------------------------
-- 7. Commandes (manager) : + horodatages prete / recuperee
-- -----------------------------------------------------------------------------
create or replace function public.commandes_manager()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc), '[]'::jsonb)
  into v_resultat
  from (
    select
      c.id, c.numero, c.type_commande, c.num_table, c.statut, c.created_at,
      round(coalesce(c.total_cfa, 0))::bigint as total_cfa,
      c.mode_paiement, c.encaisse_le, c.motif_annulation, c.session_caisse_id,
      c.prete_le, c.recuperee_le,
      u.nom as serveuse,
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', lc.id,
                 'produit_id', p.id,
                 'produit', p.nom,
                 'quantite', lc.quantite,
                 'prix_unitaire', round(lc.prix_unitaire_cfa)::bigint,
                 'statut', lc.statut_cuisine
               ) order by p.nom)
        from public.lignes_commande lc
        join public.produits p on p.id = lc.produit_id
        where lc.commande_id = c.id
      ), '[]'::jsonb) as lignes
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    where c.restaurant_id = v.restaurant_id
    and (
      c.created_at >= date_trunc('day', now())
      or (c.encaisse_le is null and c.statut <> 'annulee')
    )
  ) x;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 8. Reactivite du service (manager) : delai prete -> recuperee du jour
-- -----------------------------------------------------------------------------
create or replace function public.reactivite_service()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  with
  recup as (
    select c.numero, u.nom as serveuse,
           extract(epoch from c.recuperee_le - c.prete_le)::int as delai
    from public.commandes c
    left join public.utilisateurs u on u.id = c.recuperee_par_id
    where c.restaurant_id = v.restaurant_id
    and c.recuperee_le >= date_trunc('day', now())
    and c.prete_le is not null
    and c.recuperee_le >= c.prete_le
  ),
  attente as (
    select c.numero, u.nom as serveuse,
           extract(epoch from now() - c.prete_le)::int as depuis
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    where c.restaurant_id = v.restaurant_id
    and c.statut = 'prete'
    and c.prete_le is not null
  )
  select jsonb_build_object(
    'nb_recuperees', (select count(*) from recup),
    'delai_moyen_s', coalesce((select round(avg(delai))::int from recup), 0),
    'delai_median_s', coalesce((select percentile_disc(0.5) within group (order by delai) from recup), 0),
    'delai_max_s', coalesce((select max(delai) from recup), 0),
    'par_serveuse', coalesce((
      select jsonb_agg(jsonb_build_object('serveuse', t.serveuse, 'nb', t.nb, 'delai_moyen_s', t.moy)
                       order by t.moy desc)
      from (
        select coalesce(serveuse, '?') as serveuse, count(*) as nb, round(avg(delai))::int as moy
        from recup group by serveuse
      ) t
    ), '[]'::jsonb),
    'en_attente', coalesce((
      select jsonb_agg(jsonb_build_object('numero', numero, 'serveuse', serveuse, 'depuis_s', depuis)
                       order by depuis desc)
      from attente
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 9. Droits
-- -----------------------------------------------------------------------------
revoke execute on function public.confirmer_recuperation(uuid) from public, anon;
revoke execute on function public.reactivite_service() from public, anon;
grant execute on function public.confirmer_recuperation(uuid) to authenticated;
grant execute on function public.reactivite_service() to authenticated;

commit;

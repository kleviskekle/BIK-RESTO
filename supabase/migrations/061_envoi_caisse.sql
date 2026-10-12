-- 061 - Envoi à la caisse : transfert d'encaissement serveuse → manager
-- La serveuse signale qu'elle a l'argent d'une commande encaissée et demande
-- au manager de confirmer la réception des fonds en temps réel.
-- Prérequis : migrations 001 à 060. Relancable. Tout ou rien (transaction).

begin;

-- ── 1. Colonnes sur commandes ─────────────────────────────────────────────────

alter table public.commandes
  add column if not exists remise_caisse_statut text
    check (remise_caisse_statut in ('en_attente', 'validee', 'refusee')),
  add column if not exists remise_caisse_le         timestamptz,
  add column if not exists remise_caisse_manager_id uuid
    references public.utilisateurs(id) on delete set null;

-- Index partiel : accès rapide aux demandes en attente de validation.
create index if not exists idx_commandes_remise_en_attente
  on public.commandes (restaurant_id)
  where remise_caisse_statut = 'en_attente';

-- ── 2. demander_remise_caisse (serveuse / brochettier) ────────────────────────

create or replace function public.demander_remise_caisse(p_commande_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  v_statut text;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  -- La commande doit être dans le restaurant de l'employé, encaissée, et non annulée.
  select remise_caisse_statut
  into   v_statut
  from   public.commandes
  where  id            = p_commande_id
    and  restaurant_id = v.restaurant_id
    and  statut       <> 'annulee'
    and  encaisse_le  is not null;

  if not found then
    raise exception 'COMMANDE_INTROUVABLE_OU_NON_ENCAISSEE';
  end if;

  if v_statut = 'en_attente' then
    raise exception 'REMISE_DEJA_EN_ATTENTE';
  end if;

  if v_statut = 'validee' then
    raise exception 'REMISE_DEJA_VALIDEE';
  end if;

  update public.commandes
  set    remise_caisse_statut     = 'en_attente',
         remise_caisse_le         = null,
         remise_caisse_manager_id = null
  where  id            = p_commande_id
    and  restaurant_id = v.restaurant_id;
end;
$fn$;

revoke execute on function public.demander_remise_caisse(uuid) from public, anon;
grant  execute on function public.demander_remise_caisse(uuid) to authenticated;

-- ── 3. valider_remise_caisse (manager / admin) ────────────────────────────────

create or replace function public.valider_remise_caisse(p_commande_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  update public.commandes
  set    remise_caisse_statut     = 'validee',
         remise_caisse_le         = now(),
         remise_caisse_manager_id = v.id
  where  id                   = p_commande_id
    and  restaurant_id        = v.restaurant_id
    and  remise_caisse_statut = 'en_attente';

  if not found then
    raise exception 'REMISE_INTROUVABLE_OU_NON_EN_ATTENTE';
  end if;
end;
$fn$;

revoke execute on function public.valider_remise_caisse(uuid) from public, anon;
grant  execute on function public.valider_remise_caisse(uuid) to authenticated;

-- ── 4. refuser_remise_caisse (manager / admin) ────────────────────────────────

create or replace function public.refuser_remise_caisse(p_commande_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  update public.commandes
  set    remise_caisse_statut     = 'refusee',
         remise_caisse_le         = now(),
         remise_caisse_manager_id = v.id
  where  id                   = p_commande_id
    and  restaurant_id        = v.restaurant_id
    and  remise_caisse_statut = 'en_attente';

  if not found then
    raise exception 'REMISE_INTROUVABLE_OU_NON_EN_ATTENTE';
  end if;
end;
$fn$;

revoke execute on function public.refuser_remise_caisse(uuid) from public, anon;
grant  execute on function public.refuser_remise_caisse(uuid) to authenticated;

-- ── 5. mes_commandes_du_jour : ajoute remise_caisse_statut ───────────────────
-- La signature change (nouveau champ) → DROP obligatoire avant CREATE.

drop function if exists public.mes_commandes_du_jour();

create function public.mes_commandes_du_jour()
returns table (
  id                   uuid,
  numero               int,
  type_commande        text,
  num_table            text,
  statut               text,
  total_cfa            bigint,
  nb_articles          int,
  created_at           timestamptz,
  encaissee            boolean,
  mode_paiement        text,
  prete_le             timestamptz,
  recuperee_le         timestamptz,
  lignes               jsonb,
  remise_caisse_statut text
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
  select
    c.id,
    c.numero,
    c.type_commande::text,
    c.num_table::text,
    c.statut::text,
    round(coalesce(c.total_cfa, 0))::bigint,
    coalesce((
      select sum(lc.quantite)
      from   public.lignes_commande lc
      where  lc.commande_id = c.id
    ), 0)::int,
    c.created_at,
    (c.encaisse_le is not null or c.statut = 'payee'),
    c.mode_paiement::text,
    c.prete_le,
    c.recuperee_le,
    coalesce((
      select jsonb_agg(
        jsonb_build_object('produit', p.nom, 'quantite', lc.quantite)
        order by p.nom
      )
      from   public.lignes_commande lc
      join   public.produits        p on p.id = lc.produit_id
      where  lc.commande_id = c.id
    ), '[]'::jsonb),
    c.remise_caisse_statut::text
  from   public.commandes c
  where  c.cree_par_id = v.id
    and  c.created_at >= date_trunc('day', now())
  order by c.created_at desc;
end;
$fn$;

revoke execute on function public.mes_commandes_du_jour() from public, anon;
grant  execute on function public.mes_commandes_du_jour() to authenticated;

-- ── 6. commandes_manager : ajoute remise_caisse_statut + remise_caisse_le ─────
-- Corps = migration 058 + les deux nouveaux champs dans le SELECT interne.

create or replace function public.commandes_manager()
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

  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc), '[]'::jsonb)
  into v_resultat
  from (
    select
      c.id,
      c.numero,
      c.type_commande,
      c.num_table,
      c.statut,
      c.created_at,
      round(coalesce(c.total_cfa, 0))::bigint as total_cfa,
      c.mode_paiement,
      c.encaisse_le,
      c.motif_annulation,
      c.session_caisse_id,
      c.prete_le,
      c.recuperee_le,
      c.imprime_le,
      c.remise_caisse_statut,
      c.remise_caisse_le,
      u.nom  as serveuse,
      u.role as emetteur_role,
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id',            lc.id,
                 'produit_id',    p.id,
                 'produit',       p.nom,
                 'quantite',      lc.quantite,
                 'prix_unitaire', round(lc.prix_unitaire_cfa)::bigint,
                 'statut',        lc.statut_cuisine,
                 'activite',      a.nom,
                 'poste',         a.poste_preparation
               ) order by a.nom, p.nom)
        from public.lignes_commande lc
        join public.produits       p on p.id  = lc.produit_id
        join public.me_activites   a on a.id  = p.activite_id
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

commit;

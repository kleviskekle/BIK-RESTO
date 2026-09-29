-- 022 - Module Analyses (Business Intelligence) pour manager et admin
-- Prerequis : migrations 001 a 021. Relancable. Tout ou rien (transaction).
--
--   * commandes : annulee_par_id, annulee_le (qui a annule, et quand) ;
--     annuler_commande les renseigne (version 004 + ces champs). Les
--     annulations anterieures restent sans responsable connu.
--   * analyses_periode(debut, fin) : sur les commandes creees dans la periode
--     (etablissement de l'employe connecte) :
--       resume, produits (quantite, CA, activite), personnel (commandes, CA,
--       ticket moyen), creneaux de 30 min, modes de reglement, annulations
--       (motif, responsable), zones (table ou type de service).
--     Montants en FCFA entiers. Commandes annulees exclues des ventes.

begin;

alter table public.commandes add column if not exists annulee_par_id uuid references public.utilisateurs (id);
alter table public.commandes add column if not exists annulee_le timestamptz;

-- -----------------------------------------------------------------------------
-- 1. Annulation : + responsable et heure
-- -----------------------------------------------------------------------------
create or replace function public.annuler_commande(p_commande_id uuid, p_motif text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if p_motif is null or length(trim(p_motif)) < 3 then
    raise exception 'MOTIF_OBLIGATOIRE';
  end if;

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if c.statut = 'annulee' then
    raise exception 'COMMANDE_CLOTUREE';
  end if;
  if c.encaisse_le is not null or c.statut = 'payee' then
    raise exception 'COMMANDE_ENCAISSEE';
  end if;

  update public.produits p
  set stock_actuel = coalesce(p.stock_actuel, 0) + l.q
  from (
    select lc.produit_id, sum(lc.quantite) as q
    from public.lignes_commande lc
    where lc.commande_id = p_commande_id
    group by lc.produit_id
  ) l
  where p.id = l.produit_id
  and coalesce(p.suivi_stock, false);

  update public.commandes
  set statut = 'annulee',
      motif_annulation = trim(p_motif),
      annulee_par_id = v.id,
      annulee_le = now()
  where id = p_commande_id;

  return jsonb_build_object('statut', 'annulee');
end;
$fn$;

-- -----------------------------------------------------------------------------
-- 2. Analyses d'une periode
-- -----------------------------------------------------------------------------
create or replace function public.analyses_periode(p_debut timestamptz, p_fin timestamptz)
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

  if p_debut is null or p_fin is null or p_fin <= p_debut or p_fin - p_debut > interval '400 days' then
    raise exception 'PERIODE_INVALIDE';
  end if;

  with cmd as (
    select c.*
    from public.commandes c
    where c.restaurant_id = v.restaurant_id
    and c.created_at >= p_debut
    and c.created_at < p_fin
  ),
  valides as (
    select * from cmd where statut <> 'annulee'
  )
  select jsonb_build_object(
    'resume', (
      select jsonb_build_object(
        'nb_commandes', count(*),
        'ca', round(coalesce(sum(total_cfa), 0))::bigint,
        'encaisse', round(coalesce(sum(total_cfa) filter (where encaisse_le is not null or statut = 'payee'), 0))::bigint,
        'nb_annulees', (select count(*) from cmd where statut = 'annulee'),
        'montant_annule', (select round(coalesce(sum(total_cfa), 0))::bigint from cmd where statut = 'annulee')
      )
      from valides
    ),
    'produits', coalesce((
      select jsonb_agg(x order by x.quantite desc, x.ca desc)
      from (
        select p.nom as produit, a.nom as activite,
               sum(lc.quantite)::int as quantite,
               round(sum(lc.quantite * lc.prix_unitaire_cfa))::bigint as ca
        from valides c
        join public.lignes_commande lc on lc.commande_id = c.id
        join public.produits p on p.id = lc.produit_id
        join public.me_activites a on a.id = p.activite_id
        group by p.nom, a.nom
      ) x
    ), '[]'::jsonb),
    'personnel', coalesce((
      select jsonb_agg(x order by x.ca desc)
      from (
        select coalesce(u.nom, 'Inconnu') as nom, u.role::text as role,
               count(*)::int as nb_commandes,
               round(sum(c.total_cfa))::bigint as ca
        from valides c
        left join public.utilisateurs u on u.id = c.cree_par_id
        group by u.id, u.nom, u.role
      ) x
    ), '[]'::jsonb),
    'creneaux', coalesce((
      select jsonb_agg(x order by x.debut)
      from (
        select to_timestamp(floor(extract(epoch from c.created_at) / 1800) * 1800) as debut,
               count(*)::int as nb,
               round(sum(c.total_cfa))::bigint as ca
        from valides c
        group by 1
      ) x
    ), '[]'::jsonb),
    'modes', coalesce((
      select jsonb_agg(x order by x.montant desc)
      from (
        select coalesce(c.mode_paiement::text, 'inconnu') as mode,
               count(*)::int as nb,
               round(sum(c.total_cfa))::bigint as montant
        from valides c
        where c.encaisse_le is not null or c.statut = 'payee'
        group by 1
      ) x
    ), '[]'::jsonb),
    'annulations', coalesce((
      select jsonb_agg(x order by x.created_at desc)
      from (
        select c.numero, c.created_at, c.annulee_le,
               round(coalesce(c.total_cfa, 0))::bigint as total,
               c.motif_annulation as motif,
               u.nom as annulee_par,
               e.nom as emetteur
        from cmd c
        left join public.utilisateurs u on u.id = c.annulee_par_id
        left join public.utilisateurs e on e.id = c.cree_par_id
        where c.statut = 'annulee'
        order by c.created_at desc
        limit 200
      ) x
    ), '[]'::jsonb),
    'zones', coalesce((
      select jsonb_agg(x order by x.ca desc)
      from (
        select case
                 when nullif(trim(c.num_table), '') is not null then 'Table ' || trim(c.num_table)
                 when c.type_commande = 'sur_place' then 'Sur place'
                 else 'A emporter'
               end as zone,
               count(*)::int as nb,
               round(sum(c.total_cfa))::bigint as ca
        from valides c
        group by 1
      ) x
    ), '[]'::jsonb)
  )
  into v_resultat;

  return v_resultat;
end;
$fn$;

revoke execute on function public.analyses_periode(timestamptz, timestamptz) from public, anon;
grant execute on function public.analyses_periode(timestamptz, timestamptz) to authenticated;

commit;

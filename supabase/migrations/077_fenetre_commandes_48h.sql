-- Migration 077 : fenêtre glissante 48h (configurable) pour mes_commandes_du_jour
-- et commandes_manager. Résout la coupure à minuit.

-- ── 1. mes_commandes_du_jour(p_heures) ────────────────────────────────────────
-- p_heures = 0  → depuis le début de la journée en heure locale (Africa/Douala)
-- p_heures = 48 → fenêtre glissante de 48 h (défaut)

drop function if exists public.mes_commandes_du_jour();
drop function if exists public.mes_commandes_du_jour(int);

create function public.mes_commandes_du_jour(p_heures int default 48)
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
  v        public.utilisateurs%rowtype;
  v_depuis timestamptz;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  v_depuis := case
    when p_heures = 0
      -- Minuit heure locale Africa/Douala (UTC+1)
      then (date_trunc('day', now() at time zone 'Africa/Douala') at time zone 'Africa/Douala')
    else
      now() - (p_heures || ' hours')::interval
  end;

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
    and  c.created_at >= v_depuis
  order by c.created_at desc;
end;
$fn$;

revoke execute on function public.mes_commandes_du_jour(int) from public, anon;
grant  execute on function public.mes_commandes_du_jour(int) to authenticated;

-- ── 2. commandes_manager : fenêtre 48h ────────────────────────────────────────
-- Remplace la coupure à minuit par une fenêtre glissante de 48h, tout en
-- gardant toujours visibles les commandes non clôturées.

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
        c.created_at >= now() - interval '48 hours'
        or (c.encaisse_le is null and c.statut <> 'annulee')
      )
  ) x;

  return v_resultat;
end;
$fn$;

-- 010 - Suivi des ventes de la serveuse + totaux par caisse pour le manager
-- Prerequis : migrations 001 a 009. Relancable. Tout ou rien (transaction).
--
-- Chaque commande est deja liee a son employe (commandes.cree_par_id) et a
-- sa caisse (commandes.session_caisse_id). Cette migration expose :
--   * a l'employe : l'etat d'encaissement de ses commandes du jour (compteur) ;
--   * au manager : total vendu et total encaisse de chaque caisse.

begin;

-- -----------------------------------------------------------------------------
-- Commandes du jour de l'employe connecte, avec encaissement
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
  mode_paiement text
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
         c.mode_paiement::text
  from public.commandes c
  where c.cree_par_id = v.id
  and c.created_at >= date_trunc('day', now())
  order by c.created_at desc;
end;
$fn$;

revoke execute on function public.mes_commandes_du_jour() from public, anon;
grant execute on function public.mes_commandes_du_jour() to authenticated;

-- -----------------------------------------------------------------------------
-- Caisses (manager) : + total vendu et total encaisse par caisse
-- -----------------------------------------------------------------------------
create or replace function public.sessions_caisse_manager()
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

  select coalesce(jsonb_agg(to_jsonb(x) order by (x.statut <> 'ouverte'), x.heure_ouverture desc), '[]'::jsonb)
  into v_resultat
  from (
    select
      s.id, s.statut, s.heure_ouverture, s.heure_fermeture,
      s.serveuse_id,
      u.nom as serveuse,
      m.nom as manager,
      round(coalesce(s.total_theorique_cfa, 0))::bigint as total_theorique,
      round(coalesce(s.total_reel_verse_cfa, 0))::bigint as total_reel,
      round(coalesce(s.ecart_cfa, 0))::bigint as ecart,
      st.nb_commandes, st.total_ventes, st.total_encaisse,
      st.especes, st.carte, st.mobile_money,
      st.nb_non_encaissees, st.montant_non_encaisse
    from public.sessions_caisse s
    left join public.utilisateurs u on u.id = s.serveuse_id
    left join public.utilisateurs m on m.id = s.manager_id
    cross join lateral (
      select
        count(*) filter (where c.statut <> 'annulee') as nb_commandes,
        round(coalesce(sum(c.total_cfa) filter (where c.statut <> 'annulee'), 0))::bigint as total_ventes,
        round(coalesce(sum(c.total_cfa) filter (
          where c.encaisse_le is not null and c.statut <> 'annulee'), 0))::bigint as total_encaisse,
        round(coalesce(sum(c.total_cfa) filter (
          where c.encaisse_le is not null and c.statut <> 'annulee' and c.mode_paiement = 'espece'), 0))::bigint as especes,
        round(coalesce(sum(c.total_cfa) filter (
          where c.encaisse_le is not null and c.statut <> 'annulee' and c.mode_paiement = 'carte'), 0))::bigint as carte,
        round(coalesce(sum(c.total_cfa) filter (
          where c.encaisse_le is not null and c.statut <> 'annulee' and c.mode_paiement = 'mobile_money'), 0))::bigint as mobile_money,
        count(*) filter (where c.encaisse_le is null and c.statut <> 'annulee') as nb_non_encaissees,
        round(coalesce(sum(c.total_cfa) filter (
          where c.encaisse_le is null and c.statut <> 'annulee'), 0))::bigint as montant_non_encaisse
      from public.commandes c
      where c.session_caisse_id = s.id
    ) st
    where s.restaurant_id = v.restaurant_id
    and (s.statut = 'ouverte' or s.heure_fermeture >= date_trunc('day', now()))
  ) x;

  return v_resultat;
end;
$fn$;

commit;

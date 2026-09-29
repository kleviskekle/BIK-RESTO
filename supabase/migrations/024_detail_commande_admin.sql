-- 024 - Detail de commande en lecture seule ; annulation reservee a l'admin
-- Prerequis : migrations 001 a 023. Relancable. Tout ou rien (transaction).
--
--   * annuler_commande : reservee a l'admin (motif obligatoire, responsable
--     et heure enregistres). Le manager n'annule plus (ROLE_INTERDIT).
--   * commandes_manager : + role de l'emetteur, et pour chaque article son
--     activite et son poste (routage : cuisine, grill ou vente directe).
-- Versions 022 (annuler_commande) et 011 (commandes_manager) + ces changements.

begin;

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
  v := public.exiger_employe(array['admin']);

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
      u.role as emetteur_role,
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', lc.id,
                 'produit_id', p.id,
                 'produit', p.nom,
                 'quantite', lc.quantite,
                 'prix_unitaire', round(lc.prix_unitaire_cfa)::bigint,
                 'statut', lc.statut_cuisine,
                 'activite', a.nom,
                 'poste', a.poste_preparation
               ) order by a.nom, p.nom)
        from public.lignes_commande lc
        join public.produits p on p.id = lc.produit_id
        join public.me_activites a on a.id = p.activite_id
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

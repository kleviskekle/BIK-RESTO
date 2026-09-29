-- 003 - Ecran cuisine (KDS) et temps reel
-- Prerequis : migrations 001 et 002.
-- Script relancable (idempotent). Tout ou rien (transaction).

begin;

-- -----------------------------------------------------------------------------
-- Helper : etablissement de l'employe connecte
-- -----------------------------------------------------------------------------
create or replace function public.restaurant_courant()
returns uuid
language sql
stable
security definer
set search_path = public
as $fn$
  select s.restaurant_id
  from public.sessions_employes s
  where s.auth_uid = auth.uid()
  and s.ouverte_le > now() - public.duree_session_employe();
$fn$;

revoke execute on function public.restaurant_courant() from public, anon;
grant execute on function public.restaurant_courant() to authenticated;

-- -----------------------------------------------------------------------------
-- Lecture des commandes (necessaire a Supabase Realtime, qui applique la RLS) :
--   cuisine / manager / admin : toutes les commandes de l'etablissement
--   serveuse : uniquement les siennes
-- Les ecritures restent reservees aux fonctions SECURITY DEFINER.
-- -----------------------------------------------------------------------------
grant select on public.commandes to authenticated;

drop policy if exists commandes_lecture_equipe on public.commandes;
create policy commandes_lecture_equipe
on public.commandes
for select
to authenticated
using (
  restaurant_id = (select public.restaurant_courant())
  and (
    (select public.role_courant()) in ('cuisinier', 'manager', 'admin')
    or cree_par_id = (select public.utilisateur_courant_id())
  )
);

-- Publication Realtime
do $fn$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'commandes'
  ) then
    alter publication supabase_realtime add table public.commandes;
  end if;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Activites de l'etablissement (filtres par poste : grill, glacier...)
-- -----------------------------------------------------------------------------
create or replace function public.lister_activites()
returns table (id uuid, nom text)
language plpgsql
stable
security definer
set search_path = public
as $fn$
#variable_conflict use_column
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'cuisinier', 'manager', 'admin']);
  return query
  select a.id, a.nom::text
  from public.me_activites a
  where a.restaurant_id = v.restaurant_id
  order by a.nom;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Commandes a afficher en cuisine (non cloturees, dernieres 24 h), avec lignes
-- -----------------------------------------------------------------------------
create or replace function public.commandes_cuisine()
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
  v := public.exiger_employe(array['cuisinier', 'manager', 'admin']);

  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at), '[]'::jsonb)
  into v_resultat
  from (
    select
      c.id,
      c.numero,
      c.type_commande,
      c.num_table,
      c.statut,
      c.created_at,
      u.nom as serveuse,
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', lc.id,
                 'produit', p.nom,
                 'activite_id', a.id,
                 'activite', a.nom,
                 'quantite', lc.quantite,
                 'statut', lc.statut_cuisine
               ) order by a.nom, p.nom)
        from public.lignes_commande lc
        join public.produits p on p.id = lc.produit_id
        join public.me_activites a on a.id = p.activite_id
        where lc.commande_id = c.id
      ), '[]'::jsonb) as lignes
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    where c.restaurant_id = v.restaurant_id
    and c.statut in ('en_attente', 'en_cuisine', 'prete')
    and c.created_at > now() - interval '24 hours'
  ) x;

  return v_resultat;
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Changement de statut depuis la cuisine
--   p_statut = 'en_attente' | 'en_preparation' | 'prete' : applique aux lignes
--              p_lignes (null = toutes), puis recalcule le statut de la commande
--   p_statut = 'servie' : commande remise (uniquement si elle est prete)
-- Met toujours a jour la ligne de commandes => evenement Realtime pour tous.
-- -----------------------------------------------------------------------------
create or replace function public.maj_statut_cuisine(
  p_commande_id uuid,
  p_statut text,
  p_lignes uuid[] default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_commande public.commandes%rowtype;
  v_tout_pret boolean;
  v_entame boolean;
  v_nouveau text;
begin
  v := public.exiger_employe(array['cuisinier', 'manager', 'admin']);

  select * into v_commande
  from public.commandes
  where id = p_commande_id
  and restaurant_id = v.restaurant_id
  for update;

  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if v_commande.statut not in ('en_attente', 'en_cuisine', 'prete') then
    raise exception 'COMMANDE_CLOTUREE';
  end if;

  if p_statut = 'servie' then
    if v_commande.statut <> 'prete' then
      raise exception 'COMMANDE_PAS_PRETE';
    end if;
    update public.commandes set statut = 'servie' where id = p_commande_id;
    return jsonb_build_object('statut', 'servie');
  end if;

  if p_statut is null or p_statut not in ('en_attente', 'en_preparation', 'prete') then
    raise exception 'STATUT_INVALIDE';
  end if;

  update public.lignes_commande
  set statut_cuisine = p_statut
  where commande_id = p_commande_id
  and (p_lignes is null or id = any (p_lignes));

  select bool_and(statut_cuisine = 'prete'), bool_or(statut_cuisine <> 'en_attente')
  into v_tout_pret, v_entame
  from public.lignes_commande
  where commande_id = p_commande_id;

  v_nouveau := case
    when v_tout_pret then 'prete'
    when v_entame then 'en_cuisine'
    else 'en_attente'
  end;

  update public.commandes set statut = v_nouveau where id = p_commande_id;

  return jsonb_build_object('statut', v_nouveau);
end;
$fn$;

-- -----------------------------------------------------------------------------
-- Droits
-- -----------------------------------------------------------------------------
revoke execute on function public.lister_activites() from public, anon;
revoke execute on function public.commandes_cuisine() from public, anon;
revoke execute on function public.maj_statut_cuisine(uuid, text, uuid[]) from public, anon;

grant execute on function public.lister_activites() to authenticated;
grant execute on function public.commandes_cuisine() to authenticated;
grant execute on function public.maj_statut_cuisine(uuid, text, uuid[]) to authenticated;

commit;

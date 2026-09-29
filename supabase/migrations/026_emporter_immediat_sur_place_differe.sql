-- 026 - A emporter : encaisse au retrait ; Sur place : encaisse plus tard
-- Prerequis : migrations 001 a 025. Relancable. Tout ou rien (transaction).
--
--   * confirmer_recuperation (glissement du vendeur au comptoir de la cuisine) :
--       - A emporter : recuperation + encaissement immediat (mode choisi),
--         statut 'payee', fonds au nom du vendeur (comme avant) ;
--       - Sur place : recuperation seulement (statut 'recuperee', a servir) ;
--         l'argent sera recupere a table plus tard (encaisser_commande).
--   * encaisser_commande : un vendeur (serveuse, brochettier) n'encaisse que
--     ses commandes deja servies / recuperees / pretes ("Recuperer l'argent").
--     Manager et admin : inchange.
-- Versions 012 (confirmer_recuperation) et 023 (encaisser_commande) + ces regles.

begin;

create or replace function public.confirmer_recuperation(
  p_commande_id uuid,
  p_mode_paiement text default 'espece'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
  v_mode text := coalesce(p_mode_paiement, 'espece');
  v_emporter boolean;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  if v_mode not in ('espece', 'carte', 'mobile_money') then
    raise exception 'MODE_PAIEMENT_INVALIDE';
  end if;

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;

  if v.role::text in ('serveuse', 'brochettier') and c.cree_par_id is distinct from v.id then
    raise exception 'ROLE_INTERDIT';
  end if;

  -- Deja recuperee : on renvoie l'etat (double glissement, reseau lent).
  if c.recuperee_le is not null then
    return jsonb_build_object(
      'statut', c.statut, 'recuperee_le', c.recuperee_le,
      'encaisse_le', c.encaisse_le, 'mode_paiement', c.mode_paiement
    );
  end if;

  if c.statut <> 'prete' then
    raise exception 'COMMANDE_PAS_PRETE';
  end if;

  v_emporter := c.type_commande <> 'sur_place';

  if v_emporter or c.encaisse_le is not null then
    -- A emporter : le client paie en prenant sa commande (ou deja encaissee)
    update public.commandes
    set statut = 'payee',
        recuperee_le = now(),
        recuperee_par_id = v.id,
        encaisse_le = coalesce(encaisse_le, now()),
        encaisse_par_id = coalesce(encaisse_par_id, v.id),
        mode_paiement = coalesce(mode_paiement, v_mode)
    where id = p_commande_id
    returning * into c;
  else
    -- Sur place : servie a table, argent a recuperer plus tard
    update public.commandes
    set statut = 'recuperee',
        recuperee_le = now(),
        recuperee_par_id = v.id
    where id = p_commande_id
    returning * into c;
  end if;

  return jsonb_build_object(
    'statut', c.statut, 'recuperee_le', c.recuperee_le,
    'encaisse_le', c.encaisse_le, 'mode_paiement', c.mode_paiement,
    'total_cfa', round(coalesce(c.total_cfa, 0))::bigint
  );
end;
$fn$;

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
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);

  if p_mode_paiement is null or p_mode_paiement not in ('espece', 'carte', 'mobile_money') then
    raise exception 'MODE_PAIEMENT_INVALIDE';
  end if;

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if v.role::text in ('serveuse', 'brochettier') then
    if c.cree_par_id is distinct from v.id then
      raise exception 'ROLE_INTERDIT';
    end if;
    -- "Recuperer l'argent" : seulement une commande deja servie a table
    if c.statut not in ('prete', 'recuperee', 'servie') then
      raise exception 'COMMANDE_PAS_SERVIE';
    end if;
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

revoke execute on function public.confirmer_recuperation(uuid, text) from public, anon;
grant execute on function public.confirmer_recuperation(uuid, text) to authenticated;
revoke execute on function public.encaisser_commande(uuid, text) from public, anon;
grant execute on function public.encaisser_commande(uuid, text) to authenticated;

commit;

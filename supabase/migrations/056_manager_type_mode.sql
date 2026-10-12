-- 056 - enregistrer_utilisateur : p_type_mode optionnel pour les managers
-- Permet à l'admin (ou à lui-même) de définir le mode du restaurant
-- (FULL_RESTO | DIRECT_SALE) lors de la création d'un compte manager.
-- Aucun effet pour les autres rôles. null = inchangé.
-- Relancable. Tout ou rien.

begin;

-- Remplace la signature (uuid, text×5) par (uuid, text×6)
drop function if exists public.enregistrer_utilisateur(uuid, text, text, text, text, text);

create or replace function public.enregistrer_utilisateur(
  p_id          uuid,
  p_prenom      text,
  p_nom         text,
  p_role        text,
  p_telephone   text,
  p_code_pin    text default null,
  p_type_mode   text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  v_cible  public.utilisateurs%rowtype;
  v_prenom text := btrim(coalesce(p_prenom, ''));
  v_nom    text := btrim(coalesce(p_nom, ''));
  v_role   text := lower(btrim(coalesce(p_role, '')));
  v_tel    text := public.normaliser_telephone(p_telephone);
  v_mode   text := upper(btrim(coalesce(p_type_mode, '')));
  v_id     uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if length(v_prenom) < 1 or length(v_prenom) > 60 then raise exception 'PRENOM_INVALIDE'; end if;
  if length(v_nom)    < 1 or length(v_nom)    > 60 then raise exception 'NOM_FAMILLE_INVALIDE'; end if;
  if v_role not in ('admin', 'manager', 'serveuse', 'cuisinier', 'brochettier') then
    raise exception 'ROLE_INVALIDE';
  end if;
  if not public.peut_gerer_role(v.role::text, v_role) then raise exception 'ROLE_INTERDIT'; end if;
  if v_tel is null or v_tel !~ '^[0-9]{8}$' then raise exception 'TELEPHONE_INVALIDE'; end if;
  if exists (
    select 1 from public.utilisateurs where telephone = v_tel and id is distinct from p_id
  ) then raise exception 'TELEPHONE_EXISTE'; end if;

  if v_mode <> '' and v_role = 'manager' and v_mode not in ('FULL_RESTO', 'DIRECT_SALE') then
    raise exception 'TYPE_MODE_INVALIDE';
  end if;

  -- ── Création ──────────────────────────────────────────────────────────────
  if p_id is null then
    perform public.verifier_pin(p_code_pin);
    insert into public.utilisateurs (nom, prenom, nom_famille, role, telephone, code_pin, restaurant_id, actif)
    values (v_prenom || ' ' || v_nom, v_prenom, v_nom, v_role, v_tel, p_code_pin, v.restaurant_id, true)
    returning id into v_id;

    if v_role = 'manager' and v_mode <> '' then
      update public.restaurants set type_mode = v_mode where id = v.restaurant_id;
    end if;

    return v_id;
  end if;

  -- ── Modification ──────────────────────────────────────────────────────────
  v_cible := public.compte_gere(p_id);
  update public.utilisateurs
  set nom         = v_prenom || ' ' || v_nom,
      prenom      = v_prenom,
      nom_famille = v_nom,
      role        = v_role,
      telephone   = v_tel
  where id = v_cible.id;

  if nullif(p_code_pin, '') is not null then
    perform public.verifier_pin(p_code_pin);
    update public.utilisateurs set code_pin = p_code_pin where id = v_cible.id;
    delete from public.tentatives_pin where utilisateur_id = v_cible.id;
  end if;

  if v_role = 'manager' and v_mode <> '' then
    update public.restaurants set type_mode = v_mode where id = v_cible.restaurant_id;
  end if;

  return v_cible.id;
end;
$fn$;

revoke execute on function public.enregistrer_utilisateur(uuid, text, text, text, text, text, text) from public, anon;
grant  execute on function public.enregistrer_utilisateur(uuid, text, text, text, text, text, text) to authenticated;

commit;

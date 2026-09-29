-- 018 - Numeros de telephone a 8 chiffres exactement
-- Prerequis : migration 017. Relancable. Tout ou rien (transaction).
--
--   * enregistrer_utilisateur : le numero doit contenir exactement 8 chiffres
--     (espaces, tirets et points ignores).
--   * Comptes de demonstration : 70000001 a 70000007 (au lieu de 0100000001...).
--   * Les numeros deja enregistres qui n'ont pas 8 chiffres restent utilisables
--     pour se connecter, mais doivent etre corriges a la prochaine modification.

begin;

-- Comptes de demonstration
update public.utilisateurs u
set telephone = d.nouveau
from (values
  ('0100000001', '70000001'),
  ('0100000002', '70000002'),
  ('0100000003', '70000003'),
  ('0100000004', '70000004'),
  ('0100000005', '70000005'),
  ('0100000006', '70000006'),
  ('0100000007', '70000007')
) as d (ancien, nouveau)
where u.telephone = d.ancien
and not exists (select 1 from public.utilisateurs a where a.telephone = d.nouveau);

create or replace function public.enregistrer_utilisateur(
  p_id uuid,
  p_prenom text,
  p_nom text,
  p_role text,
  p_telephone text,
  p_code_pin text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_cible public.utilisateurs%rowtype;
  v_prenom text := btrim(coalesce(p_prenom, ''));
  v_nom text := btrim(coalesce(p_nom, ''));
  v_role text := lower(btrim(coalesce(p_role, '')));
  v_tel text := public.normaliser_telephone(p_telephone);
  v_id uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if length(v_prenom) < 1 or length(v_prenom) > 60 then
    raise exception 'PRENOM_INVALIDE';
  end if;
  if length(v_nom) < 1 or length(v_nom) > 60 then
    raise exception 'NOM_FAMILLE_INVALIDE';
  end if;
  if v_role not in ('admin', 'manager', 'serveuse', 'cuisinier', 'brochettier') then
    raise exception 'ROLE_INVALIDE';
  end if;
  if not public.peut_gerer_role(v.role::text, v_role) then
    raise exception 'ROLE_INTERDIT';
  end if;
  if v_tel is null or v_tel !~ '^[0-9]{8}$' then
    raise exception 'TELEPHONE_INVALIDE';
  end if;
  if exists (select 1 from public.utilisateurs where telephone = v_tel and id is distinct from p_id) then
    raise exception 'TELEPHONE_EXISTE';
  end if;

  if p_id is null then
    perform public.verifier_pin(p_code_pin);
    insert into public.utilisateurs (nom, prenom, nom_famille, role, telephone, code_pin, restaurant_id, actif)
    values (v_prenom || ' ' || v_nom, v_prenom, v_nom, v_role, v_tel, p_code_pin, v.restaurant_id, true)
    returning id into v_id;
    return v_id;
  end if;

  v_cible := public.compte_gere(p_id);
  update public.utilisateurs
  set nom = v_prenom || ' ' || v_nom,
      prenom = v_prenom,
      nom_famille = v_nom,
      role = v_role,
      telephone = v_tel
  where id = v_cible.id;

  if nullif(p_code_pin, '') is not null then
    perform public.verifier_pin(p_code_pin);
    update public.utilisateurs set code_pin = p_code_pin where id = v_cible.id;
    delete from public.tentatives_pin where utilisateur_id = v_cible.id;
  end if;
  return v_cible.id;
end;
$fn$;

revoke execute on function public.enregistrer_utilisateur(uuid, text, text, text, text, text) from public, anon;
grant execute on function public.enregistrer_utilisateur(uuid, text, text, text, text, text) to authenticated;

commit;

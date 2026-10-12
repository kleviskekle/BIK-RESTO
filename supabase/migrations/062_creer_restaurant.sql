-- 062 - Création de restaurant depuis l'interface admin
-- L'administrateur peut créer un nouvel établissement directement dans l'appli
-- sans passer par le dashboard Supabase.
-- Prérequis : migrations 001 à 061. Relancable. Tout ou rien (transaction).

begin;

-- ── 1. Colonne téléphone sur restaurants ──────────────────────────────────────

alter table public.restaurants
  add column if not exists telephone text;

-- ── 2. admin_creer_restaurant ─────────────────────────────────────────────────

create or replace function public.admin_creer_restaurant(
  p_nom       text,
  p_telephone text default null,
  p_adresse   text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v    public.utilisateurs%rowtype;
  v_id uuid;
begin
  v := public.exiger_employe(array['admin']);

  if trim(coalesce(p_nom, '')) = '' then
    raise exception 'NOM_RESTAURANT_OBLIGATOIRE';
  end if;

  insert into public.restaurants (nom, telephone, adresse, devise)
  values (
    trim(p_nom),
    nullif(trim(coalesce(p_telephone, '')), ''),
    nullif(trim(coalesce(p_adresse,   '')), ''),
    'FCFA'
  )
  returning id into v_id;

  return v_id;
end;
$fn$;

revoke execute on function public.admin_creer_restaurant(text, text, text) from public, anon;
grant  execute on function public.admin_creer_restaurant(text, text, text) to authenticated;

commit;

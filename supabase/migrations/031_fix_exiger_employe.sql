-- 031 - Correctif : surcharge exiger_employe(text, text)
-- Les migrations 029 (Achats) et 030 (Charges fixes) appellent
--   exiger_employe('manager', 'admin')  ← deux arguments text séparés
-- alors que la fonction originale (002) attend un seul tableau text[].
-- PostgreSQL ne trouve pas de surcharge et lève :
--   "function public.exiger_employe(unknown, unknown) does not exist"
--
-- Correction : ajouter la surcharge à deux paramètres qui délègue au tableau.
-- Idempotent. Aucune table modifiée. Pas de transaction nécessaire.

create or replace function public.exiger_employe(p_role1 text, p_role2 text)
returns public.utilisateurs
language sql
stable
security definer
set search_path = public
as $$
  select public.exiger_employe(array[p_role1, p_role2]);
$$;

revoke execute on function public.exiger_employe(text, text) from public, anon, authenticated;

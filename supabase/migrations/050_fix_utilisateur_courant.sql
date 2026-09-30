-- 050 - Correctif : créer utilisateur_courant() manquant
-- La migration 047 (multi_restaurant) appelle public.utilisateur_courant()
-- mais cette fonction n'a jamais été définie dans les migrations 001-049.
-- Elle est ici créée comme alias de utilisateur_courant_id() (migration 001).
-- Idempotent.

create or replace function public.utilisateur_courant()
returns uuid
language sql stable security definer set search_path = public
as $$
  select public.utilisateur_courant_id()
$$;

revoke execute on function public.utilisateur_courant() from public, anon;
grant  execute on function public.utilisateur_courant() to   authenticated;

-- Re-créer la policy RLS de acces_restaurants qui dépend de cette fonction
-- (la table peut ne pas exister si la migration 047 a échoué en entier)
do $$ begin
  if exists (select 1 from pg_tables
             where schemaname = 'public' and tablename = 'acces_restaurants') then
    drop policy if exists acces_lecture on public.acces_restaurants;
    execute $p$
      create policy acces_lecture on public.acces_restaurants
        for select using (utilisateur_id = (select public.utilisateur_courant()))
    $p$;
  end if;
end $$;

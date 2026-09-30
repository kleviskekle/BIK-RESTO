-- 032 - Correctif : colonne cree_le manquante dans charges_fixes
-- Si la table charges_fixes existait avant la migration 030,
-- le CREATE TABLE IF NOT EXISTS a été ignoré et cree_le n'a pas été ajoutée.
-- Le RPC stats_charges_fixes échoue alors avec :
--   "column cree_le does not exist"
-- Idempotent. Tout ou rien.

begin;

alter table public.charges_fixes
  add column if not exists cree_le timestamptz not null default now();

-- Recréer l'index qui référence cree_le (no-op s'il existe déjà)
create index if not exists idx_charges_fixes_restaurant
  on public.charges_fixes (restaurant_id, ordre_priorite, cree_le);

commit;

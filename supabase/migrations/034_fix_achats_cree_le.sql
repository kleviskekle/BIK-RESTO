-- 034 - Correctif : colonne cree_le manquante dans achats et categories_achats
-- Si ces tables existaient avant migration 029, CREATE TABLE IF NOT EXISTS les a ignorées
-- et cree_le n'a pas été ajoutée. Les RPCs échouent avec "column cree_le does not exist".
-- Idempotent. Tout ou rien.

begin;

alter table public.categories_achats
  add column if not exists cree_le timestamptz not null default now();

alter table public.achats
  add column if not exists cree_le timestamptz not null default now();

commit;

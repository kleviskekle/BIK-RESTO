-- 035 - Correctif schéma complet : toutes les colonnes manquantes dans achats/categories_achats
-- Si ces tables existaient avant migration 029, plusieurs colonnes sont absentes.
-- Cette migration ajoute toutes les colonnes manquantes de façon idempotente.
-- Idempotent. Tout ou rien.

begin;

-- -----------------------------------------------------------------------
-- categories_achats : colonnes potentiellement manquantes
-- -----------------------------------------------------------------------
alter table public.categories_achats
  add column if not exists emoji      text        not null default '🛒',
  add column if not exists predefinies boolean     not null default false,
  add column if not exists cree_le    timestamptz not null default now();

-- Contrainte unique (si absente)
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'categories_achats_unique'
      and conrelid = 'public.categories_achats'::regclass
  ) then
    alter table public.categories_achats
      add constraint categories_achats_unique unique (restaurant_id, nom);
  end if;
end;
$$;

-- -----------------------------------------------------------------------
-- achats : colonnes potentiellement manquantes
-- -----------------------------------------------------------------------
alter table public.achats
  add column if not exists note      text,
  add column if not exists achete_le timestamptz not null default now(),
  add column if not exists cree_le   timestamptz not null default now();

-- Index (no-op s'il existe déjà)
create index if not exists idx_achats_restaurant
  on public.achats (restaurant_id, achete_le desc);

-- -----------------------------------------------------------------------
-- Initialiser les catégories prédéfinies pour les restaurants existants
-- (au cas où le trigger n'a pas pu tourner à cause du schéma incomplet)
-- -----------------------------------------------------------------------
do $$
declare v_id uuid;
begin
  for v_id in select id from public.restaurants loop
    insert into public.categories_achats (restaurant_id, nom, emoji, predefinies) values
      (v_id, 'Huile',             '🛢️', true),
      (v_id, 'Légumes et autres', '🥦',  true),
      (v_id, 'Spaghetti',         '🍝',  true),
      (v_id, 'Gaz',               '💨',  true),
      (v_id, 'Charbon',           '🪵',  true),
      (v_id, 'Serviettes',        '🧻',  true),
      (v_id, 'Œufs',             '🥚',  true),
      (v_id, 'Pain chawarma',     '🌯',  true),
      (v_id, 'Pain burger',       '🍔',  true),
      (v_id, 'Mayonnaise',        '🧴',  true)
    on conflict (restaurant_id, nom) do nothing;
  end loop;
end;
$$;

commit;

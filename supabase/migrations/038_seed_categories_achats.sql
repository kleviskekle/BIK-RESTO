-- 038 - Insertion forcée des catégories par défaut (achats)
-- Exécute directement l'insert pour tous les restaurants existants,
-- avec upsert sur (restaurant_id, nom) pour être idempotent.
-- À appliquer si les catégories n'apparaissent pas dans le formulaire.

do $$
declare v_id uuid;
begin
  for v_id in select id from public.restaurants loop
    -- S'assurer que les colonnes existent avant d'insérer
    insert into public.categories_achats
      (restaurant_id, nom, emoji, predefinies)
    values
      (v_id, 'Huile',             '🛢️', true),
      (v_id, 'Légumes et autres', '🥦',  true),
      (v_id, 'Spaghetti',         '🍝',  true),
      (v_id, 'Gaz',               '💨',  true),
      (v_id, 'Charbon',           '🪵',  true),
      (v_id, 'Papier de table',   '🧻',  true),
      (v_id, 'Oeufs',             '🥚',  true),
      (v_id, 'Pain chawarma',     '🌯',  true),
      (v_id, 'Pain burger',       '🍔',  true),
      (v_id, 'Mayonnaise',        '🧴',  true)
    on conflict (restaurant_id, nom) do update
      set emoji      = excluded.emoji,
          predefinies = true;
  end loop;
end;
$$;

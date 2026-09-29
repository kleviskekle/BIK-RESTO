-- Description du schema public (lecture seule, ne modifie rien).
-- Resultat : une seule cellule JSON a copier.
select jsonb_pretty(jsonb_build_object(
  'colonnes', (
    select jsonb_object_agg(table_name, cols)
    from (
      select c.table_name,
        jsonb_agg(
          c.column_name || ' ' || c.data_type
          || coalesce('(' || c.character_maximum_length || ')', '')
          || case when c.is_nullable = 'NO' then ' NOT NULL' else '' end
          || coalesce(' DEFAULT ' || c.column_default, '')
          order by c.ordinal_position
        ) as cols
      from information_schema.columns c
      join information_schema.tables t
        on t.table_schema = c.table_schema and t.table_name = c.table_name
      where c.table_schema = 'public' and t.table_type = 'BASE TABLE'
      group by c.table_name
    ) x
  ),
  'contraintes', (
    select jsonb_object_agg(conrelid::regclass::text, defs)
    from (
      select conrelid, jsonb_agg(conname || ': ' || pg_get_constraintdef(oid) order by conname) as defs
      from pg_constraint
      where connamespace = 'public'::regnamespace and contype in ('c', 'f', 'u')
      group by conrelid
    ) y
  ),
  'rls', (
    select jsonb_object_agg(relname, relrowsecurity)
    from pg_class
    where relnamespace = 'public'::regnamespace and relkind = 'r'
  ),
  'policies', (
    select jsonb_agg(tablename || ' / ' || policyname || ' / ' || cmd || ' / ' || array_to_string(roles, ',')
      || ' / USING ' || coalesce(qual, '-') || ' / CHECK ' || coalesce(with_check, '-'))
    from pg_policies where schemaname = 'public'
  ),
  'triggers', (
    select jsonb_agg(event_object_table || ' / ' || trigger_name || ' / ' || action_timing || ' ' || event_manipulation)
    from information_schema.triggers where trigger_schema = 'public'
  ),
  'realtime', (
    select jsonb_agg(tablename) from pg_publication_tables where pubname = 'supabase_realtime'
  ),
  'nb_lignes', jsonb_build_object(
    'produits', (select count(*) from public.produits),
    'commandes', (select count(*) from public.commandes),
    'lignes_commande', (select count(*) from public.lignes_commande),
    'sessions_caisse', (select count(*) from public.sessions_caisse)
  )
)) as schema;

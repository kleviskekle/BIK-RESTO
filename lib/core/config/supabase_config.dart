/// Configuration Supabase.
///
/// Les valeurs par défaut pointent vers le projet de production. On peut les
/// surcharger au build sans toucher au code :
///   flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
///
/// La clé "publishable" est conçue pour être embarquée dans une application
/// cliente : la sécurité repose sur les règles RLS et les fonctions SQL.
/// Ne jamais mettre la clé *secrète* (service_role / sb_secret_...) ici.
abstract final class SupabaseConfig {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://iseccokaghyjooojjigu.supabase.co',
  );

  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_bCU-W0-QJYW_j_qUDwrxtw_oqQz0UV3',
  );
}

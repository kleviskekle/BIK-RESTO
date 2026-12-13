import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/admin/data/repositories/admin_repository_impl.dart';
import '../../features/admin/domain/repositories/admin_repository.dart';
import '../../features/auth/data/datasources/auth_remote_datasource.dart';
import '../../features/auth/data/repositories/auth_repository_impl.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/auth/domain/usecases/connexion_par_telephone.dart';
import '../../features/cuisine/data/datasources/cuisine_remote_datasource.dart';
import '../../features/cuisine/data/datasources/postes_local_datasource.dart';
import '../../features/cuisine/data/repositories/cuisine_repository_impl.dart';
import '../../features/cuisine/domain/repositories/cuisine_repository.dart';
import '../../features/manager/data/repositories/manager_repository_impl.dart';
import '../../features/manager/domain/repositories/manager_repository.dart';
import '../../features/serveuse/data/datasources/commande_remote_datasource.dart';
import '../../features/serveuse/data/datasources/suggestion_remote_datasource.dart';
import '../../features/serveuse/data/repositories/commande_repository_impl.dart';
import '../../features/serveuse/data/repositories/suggestion_repository_impl.dart';
import '../../features/serveuse/domain/repositories/commande_repository.dart';
import '../../features/serveuse/domain/repositories/suggestion_repository.dart';

/// Injection de dépendances : un provider par brique technique.
/// Les tests peuvent surcharger n'importe lequel via `ProviderScope(overrides:)`.

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('Surchargé dans main()'),
);

final supabaseClientProvider = Provider<SupabaseClient>(
  (ref) => Supabase.instance.client,
);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepositoryImpl(remote: AuthRemoteDataSource(ref.watch(supabaseClientProvider))),
);

final connexionParTelephoneProvider = Provider<ConnexionParTelephone>(
  (ref) => ConnexionParTelephone(ref.watch(authRepositoryProvider)),
);

final commandeRepositoryProvider = Provider<CommandeRepository>(
  (ref) => CommandeRepositoryImpl(CommandeRemoteDataSource(ref.watch(supabaseClientProvider))),
);

final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AdminRepositoryImpl(ref.watch(supabaseClientProvider)),
);

final managerRepositoryProvider = Provider<ManagerRepository>(
  (ref) => ManagerRepositoryImpl(ref.watch(supabaseClientProvider)),
);

final suggestionRepositoryProvider = Provider<SuggestionRepository>(
  (ref) => SuggestionRepositoryImpl(
    SuggestionRemoteDataSource(ref.watch(supabaseClientProvider)),
  ),
);

final cuisineRepositoryProvider = Provider<CuisineRepository>(
  (ref) => CuisineRepositoryImpl(
    remote: CuisineRemoteDataSource(ref.watch(supabaseClientProvider)),
    local: PostesLocalDataSource(ref.watch(sharedPreferencesProvider)),
  ),
);

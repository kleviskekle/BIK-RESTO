import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../data/repositories/suivi_remises_repository.dart';
import '../../domain/entities/suivi_remises.dart';

final suiviRemisesRepositoryProvider = Provider<SuiviRemisesRepository>(
  (ref) => SuiviRemisesRepository(ref.watch(supabaseClientProvider)),
);

/// Journée affichée (null = journée de service en cours).
final jourSuiviRemisesProvider = StateProvider.autoDispose<DateTime?>((ref) => null);

final suiviRemisesProvider = FutureProvider.autoDispose<SuiviRemises>((ref) {
  final jour = ref.watch(jourSuiviRemisesProvider);
  return ref.watch(suiviRemisesRepositoryProvider).lire(jour: jour);
});

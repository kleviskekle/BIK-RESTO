import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../data/repositories/pilotage_suggestions_repository.dart';
import '../../domain/entities/pilotage_suggestions.dart';

final pilotageSuggestionsRepositoryProvider = Provider<PilotageSuggestionsRepository>(
  (ref) => PilotageSuggestionsRepository(ref.watch(supabaseClientProvider)),
);

/// Période du tableau de bord, en jours glissants (1, 7 ou 30).
final periodeVentesSuggereesProvider = StateProvider.autoDispose<int>((ref) => 30);

final tableauVentesSuggereesProvider = FutureProvider.autoDispose<TableauVentesSuggerees>((ref) {
  final jours = ref.watch(periodeVentesSuggereesProvider);
  final fin = DateTime.now();
  final debut = jours == 1
      ? DateTime(fin.year, fin.month, fin.day)
      : fin.subtract(Duration(days: jours));
  return ref.watch(pilotageSuggestionsRepositoryProvider).tableau(debut: debut, fin: fin);
});

final parametresSuggestionProvider = FutureProvider.autoDispose<ParametresSuggestion>(
  (ref) => ref.watch(pilotageSuggestionsRepositoryProvider).parametres(),
);

final boostsSuggestionProvider = FutureProvider.autoDispose<List<BoostSuggestion>>(
  (ref) => ref.watch(pilotageSuggestionsRepositoryProvider).boosts(),
);

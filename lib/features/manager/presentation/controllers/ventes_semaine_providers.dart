import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../data/repositories/ventes_semaine_repository.dart';
import '../../domain/entities/ventes_semaine.dart';
import 'manager_providers.dart';

final ventesSemaineRepositoryProvider = Provider<VentesSemaineRepository>(
  (ref) => VentesSemaineRepository(ref.watch(supabaseClientProvider)),
);

/// Semaine en cours (lundi -> dimanche). Relue à chaque changement du
/// montant ou du nombre de commandes encaissées aujourd'hui.
final ventesSemaineProvider = FutureProvider.autoDispose<VentesSemaine>((ref) {
  final rid = ref.watch(restaurantActifManagerProvider);
  ref.watch(tableauBordProvider.select((t) => t.valueOrNull?.caEncaisse));
  ref.watch(tableauBordProvider.select((t) => t.valueOrNull?.nbEncaissees));
  return ref.watch(ventesSemaineRepositoryProvider).lire(restaurantId: rid);
});

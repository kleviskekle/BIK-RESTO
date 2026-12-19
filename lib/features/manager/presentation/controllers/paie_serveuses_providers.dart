import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../data/repositories/paie_serveuses_repository.dart';
import '../../domain/entities/paie_serveuses.dart';

final paieServeusesRepositoryProvider = Provider<PaieServeusesRepository>(
  (ref) => PaieServeusesRepository(ref.watch(supabaseClientProvider)),
);

/// Clé : un jour de la semaine voulue au format AAAA-MM-JJ, ou null pour la
/// semaine en cours.
final paieServeusesProvider = FutureProvider.autoDispose.family<PaieServeuses, String?>(
  (ref, jour) => ref.watch(paieServeusesRepositoryProvider).lire(jour: jour),
);

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../data/repositories/pourboires_equipe_repository.dart';
import '../../domain/entities/pourboires_equipe.dart';

final pourboiresEquipeRepositoryProvider = Provider<PourboiresEquipeRepository>(
  (ref) => PourboiresEquipeRepository(ref.watch(supabaseClientProvider)),
);

final pourboiresEquipeProvider = FutureProvider.autoDispose<PourboiresEquipe>(
  (ref) => ref.watch(pourboiresEquipeRepositoryProvider).lire(),
);

/// Pourboires déjà remis : toutes les serveuses (null) ou une seule (son id).
final remisesPourboireProvider =
    FutureProvider.autoDispose.family<List<RemisePourboire>, String?>(
  (ref, utilisateurId) =>
      ref.watch(pourboiresEquipeRepositoryProvider).remises(utilisateurId: utilisateurId),
);

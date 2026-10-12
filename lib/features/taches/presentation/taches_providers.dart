import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../shared/domain/evenement_temps_reel.dart';
import '../../auth/presentation/controllers/session_controller.dart';
import '../data/taches_repository_impl.dart';
import '../domain/tache_programmee.dart';
import '../domain/taches_repository.dart';

final tachesRepositoryProvider = Provider<TachesRepository>(
  (ref) => TachesRepositoryImpl(ref.watch(supabaseClientProvider)),
);

/// Manager : liste des tâches du restaurant (dernières 24 h + futures).
final tachesManagerProvider = FutureProvider.autoDispose<List<TacheProgrammee>>(
  (ref) => ref.watch(tachesRepositoryProvider).listerTachesManager(),
);

/// Serveuse : tâches en attente, tenues à jour en temps réel (pour CoucheTaches).
final tachesServeuseProvider =
    AsyncNotifierProvider<TachesServeuseControleur, List<TacheProgrammee>>(
        TachesServeuseControleur.new);

class TachesServeuseControleur extends AsyncNotifier<List<TacheProgrammee>> {
  Timer? _differe;

  TachesRepository get _repo => ref.read(tachesRepositoryProvider);

  @override
  Future<List<TacheProgrammee>> build() async {
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    if (session is! EmployeConnecte) return const [];

    final abonnement = _repo.suivreChangements(session.restaurant.id).listen((e) {
      if (e != EvenementTempsReel.deconnecte) _bientot();
    });
    final secours = Timer.periodic(const Duration(seconds: 60), (_) => actualiser());
    ref.onDispose(() {
      abonnement.cancel();
      secours.cancel();
      _differe?.cancel();
    });
    return _repo.mesTachesActives();
  }

  void _bientot() {
    _differe?.cancel();
    _differe = Timer(const Duration(milliseconds: 300), actualiser);
  }

  Future<void> actualiser() async {
    try {
      state = AsyncData(await _repo.mesTachesActives());
    } catch (_) {}
  }
}

/// Serveuse : toutes ses tâches (7 j passés + futures) pour le panel de suivi.
final mesTachesServeuseListProvider =
    FutureProvider.autoDispose<List<TacheProgrammee>>(
  (ref) => ref.watch(tachesRepositoryProvider).mesTachesServeuse(),
);

/// Synchronisation temps réel pour la vue manager (invalide tachesManagerProvider
/// à chaque changement sur scheduled_tasks).
final synchroTachesManagerProvider = Provider.autoDispose<void>((ref) {
  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session is! EmployeConnecte) return;

  Timer? differe;
  final abonnement = ref
      .read(tachesRepositoryProvider)
      .suivreChangements(session.restaurant.id)
      .listen((e) {
    if (e == EvenementTempsReel.changement) {
      differe?.cancel();
      differe = Timer(
        const Duration(milliseconds: 400),
        () => ref.invalidate(tachesManagerProvider),
      );
    }
  });
  final secours = Timer.periodic(const Duration(seconds: 30), (_) {
    ref.invalidate(tachesManagerProvider);
  });
  ref.onDispose(() {
    abonnement.cancel();
    secours.cancel();
    differe?.cancel();
  });
});

/// Actions : crée / supprime une tâche côté manager.
final actionsTachesProvider = Provider.autoDispose<ActionsTaches>(ActionsTaches.new);

class ActionsTaches {
  ActionsTaches(this._ref);

  final Ref _ref;

  TachesRepository get _repo => _ref.read(tachesRepositoryProvider);

  Future<void> creerTache({
    required String title,
    String? description,
    String? assignedToUserId,
    required DateTime executionTime,
    String recurrence = 'none',
  }) async {
    await _repo.creerTache(
      title: title,
      description: description,
      assignedToUserId: assignedToUserId,
      executionTime: executionTime,
      recurrence: recurrence,
    );
    _ref.invalidate(tachesManagerProvider);
  }

  Future<void> supprimerTache(String id) async {
    await _repo.supprimerTache(id);
    _ref.invalidate(tachesManagerProvider);
  }

  Future<void> demarrerTache(String id) async {
    await _repo.demarrerTache(id);
    _ref.invalidate(tachesManagerProvider);
    await _ref.read(tachesServeuseProvider.notifier).actualiser();
    _ref.invalidate(mesTachesServeuseListProvider);
  }

  Future<void> terminerTache(String id) async {
    await _repo.terminerTache(id);
    _ref.invalidate(tachesManagerProvider);
    await _ref.read(tachesServeuseProvider.notifier).actualiser();
    _ref.invalidate(mesTachesServeuseListProvider);
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/errors/failures.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/commande_cuisine.dart';
import '../../domain/repositories/cuisine_repository.dart';

/// Activités de l'établissement (choix des postes affichés).
final activitesProvider = FutureProvider.autoDispose<List<Activite>>(
  (ref) => ref.watch(cuisineRepositoryProvider).listerActivites(),
);

/// Postes affichés sur cette tablette (vide = tous), mémorisés sur l'appareil.
final postesProvider = NotifierProvider.autoDispose<PostesController, Set<String>>(
  PostesController.new,
);

class PostesController extends AutoDisposeNotifier<Set<String>> {
  @override
  Set<String> build() => ref.watch(cuisineRepositoryProvider).postesAppareil();

  void definir(Set<String> activites) {
    state = activites;
    ref.read(cuisineRepositoryProvider).definirPostesAppareil(activites);
  }
}

/// true quand le canal temps réel est connecté.
final tempsReelConnecteProvider = StateProvider.autoDispose<bool>((ref) => false);

/// Horloge pour les durées d'attente (« 7 min »), rafraîchie toutes les 30 s.
final horlogeProvider = StreamProvider.autoDispose<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(seconds: 30), (_) => DateTime.now());
});

/// Historique du jour (commandes terminées pour le poste), lecture seule.
/// Rafraîchi avec l'écran de travail (temps réel + secours).
final historiqueCuisineProvider = FutureProvider.autoDispose<List<CommandeCuisine>>(
  (ref) => ref.watch(cuisineRepositoryProvider).listerHistorique(),
);

final kdsProvider = AsyncNotifierProvider.autoDispose<KdsController, TableauCuisine>(
  KdsController.new,
);

/// Commandes en cuisine : temps réel + actualisation de secours + mises à
/// jour optimistes (l'écran réagit avant la réponse du réseau).
class KdsController extends AutoDisposeAsyncNotifier<TableauCuisine> {
  static const _secours = Duration(seconds: 30);
  static const _regroupement = Duration(milliseconds: 300);

  Timer? _differe;
  bool _actif = true;

  CuisineRepository get _repo => ref.read(cuisineRepositoryProvider);

  @override
  Future<TableauCuisine> build() async {
    _actif = true;
    ref.onDispose(() {
      _actif = false;
      _differe?.cancel();
    });

    final session = ref.read(sessionControllerProvider).valueOrNull;
    if (session is EmployeConnecte) {
      final abonnement = _repo.suivreChangements(session.restaurant.id).listen((evenement) {
        switch (evenement) {
          case EvenementTempsReel.connecte:
            _signalerConnexion(true);
            _rafraichirBientot(); // rattrape ce qui a pu être manqué
          case EvenementTempsReel.deconnecte:
            _signalerConnexion(false);
          case EvenementTempsReel.changement:
            _rafraichirBientot();
        }
      });
      ref.onDispose(abonnement.cancel);
    }

    final minuteur = Timer.periodic(_secours, (_) => rafraichir());
    ref.onDispose(minuteur.cancel);

    return _repo.listerCommandes();
  }

  /// Recharge depuis le serveur ; en cas d'échec, garde l'affichage actuel.
  Future<void> rafraichir() async {
    if (_actif) ref.invalidate(historiqueCuisineProvider);
    try {
      final tableau = await _repo.listerCommandes();
      if (_actif) state = AsyncData(tableau);
    } on Failure catch (e, pile) {
      if (_actif && !state.hasValue) state = AsyncError(e, pile);
    }
  }

  /// Passe les lignes du poste « en préparation ».
  Future<void> commencer(CommandeCuisine c, Set<String> postes) =>
      _lignes(c, StatutCuisine.enPreparation, postes);

  /// Passe les lignes du poste « prêtes ».
  Future<void> terminer(CommandeCuisine c, Set<String> postes) => _lignes(c, StatutCuisine.prete, postes);

  /// Revient d'une étape (erreur de manipulation).
  Future<void> reculer(CommandeCuisine c, Set<String> postes) {
    final precedent = switch (c.etapePour(postes)) {
      StatutCuisine.prete => StatutCuisine.enPreparation,
      _ => StatutCuisine.enAttente,
    };
    return _lignes(c, precedent, postes);
  }

  /// Coche / décoche une ligne.
  Future<void> basculerLigne(CommandeCuisine c, LigneCuisine ligne) {
    final cible = ligne.statut == StatutCuisine.prete ? StatutCuisine.enPreparation : StatutCuisine.prete;
    return _appliquer(
      c.id,
      (x) => x.avecStatutLignes(cible, [ligne.id]),
      () => _repo.changerStatutLignes(c.id, cible, [ligne.id]),
    );
  }

  /// Commande remise au client : elle quitte l'écran.
  Future<void> remettre(CommandeCuisine c) =>
      _appliquer(c.id, (x) => x.servie(), () => _repo.marquerServie(c.id));

  Future<void> _lignes(CommandeCuisine c, StatutCuisine s, Set<String> postes) {
    final ids = postes.isEmpty ? null : c.lignesDuPoste(postes).map((l) => l.id).toList();
    return _appliquer(
      c.id,
      (x) => x.avecStatutLignes(s, ids),
      () => _repo.changerStatutLignes(c.id, s, ids),
    );
  }

  Future<void> _appliquer(
    String commandeId,
    CommandeCuisine Function(CommandeCuisine) transformation,
    Future<void> Function() appel,
  ) async {
    final avant = state.valueOrNull;
    if (avant != null) {
      state = AsyncData(avant.avecCommandes([
        for (final c in avant.commandes)
          if (c.id != commandeId) c else transformation(c),
      ].where((c) => c.statut.visibleEnCuisine).toList()));
    }
    try {
      await appel();
    } on Failure {
      await rafraichir(); // on revient à l'état réel du serveur
      rethrow;
    }
    _rafraichirBientot();
  }

  void _rafraichirBientot() {
    _differe?.cancel();
    _differe = Timer(_regroupement, rafraichir);
  }

  void _signalerConnexion(bool connecte) {
    if (_actif) ref.read(tempsReelConnecteProvider.notifier).state = connecte;
  }
}

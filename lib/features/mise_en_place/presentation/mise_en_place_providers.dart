import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/errors/failures.dart';
import '../data/mise_en_place_repository.dart';
import '../domain/mise_en_place.dart';

final miseEnPlaceRepositoryProvider = Provider<MiseEnPlaceRepository>(
  (ref) => MiseEnPlaceRepository(ref.watch(supabaseClientProvider)),
);

/// true si l'erreur vient de la base pas encore mise à jour (migration 094).
bool baseMiseEnPlaceAbsente(Object? e) => e is ServeurFailure && e.message.contains('Fonctions SQL absentes');

/// Demande repoussée par la cuisine (« Plus tard ») : pas de plein écran avant.
final reportMiseEnPlaceJusquaProvider = StateProvider<DateTime?>((ref) => null);

/// true si le plein écran « Démarrez N shawarmas » doit s'afficher maintenant.
bool miseEnPlaceAFaire(EtatMiseEnPlace? etat, DateTime? reportJusqua, DateTime maintenant) =>
    etat != null && etat.demandeAction && (reportJusqua == null || maintenant.isAfter(reportJusqua));

/// État de la mise en place, relu toutes les 30 s et à chaque changement des
/// commandes (l'écran cuisine appelle [rafraichir]) : le décompte suit les ventes.
final etatMiseEnPlaceProvider =
    AsyncNotifierProvider.autoDispose.family<EtatMiseEnPlaceController, EtatMiseEnPlace, String?>(
  EtatMiseEnPlaceController.new,
);

class EtatMiseEnPlaceController extends AutoDisposeFamilyAsyncNotifier<EtatMiseEnPlace, String?> {
  static const intervalle = Duration(seconds: 30);

  MiseEnPlaceRepository get _repo => ref.read(miseEnPlaceRepositoryProvider);
  bool _actif = true;

  @override
  Future<EtatMiseEnPlace> build(String? restaurantId) async {
    _actif = true;
    ref.onDispose(() => _actif = false);
    final minuteur = Timer.periodic(intervalle, (_) => rafraichir());
    ref.onDispose(minuteur.cancel);
    return _repo.etat(restaurantId: restaurantId);
  }

  /// Relecture silencieuse ; en cas d'échec (réseau, base pas encore à jour),
  /// garde l'affichage actuel : la mise en place ne doit jamais gêner l'écran cuisine.
  Future<void> rafraichir() async {
    try {
      final e = await _repo.etat(restaurantId: arg);
      if (_actif) state = AsyncData(e);
    } catch (e, pile) {
      if (_actif && !state.hasValue) state = AsyncError(e, pile);
    }
  }

  Future<void> _appliquer(Future<EtatMiseEnPlace> Function() appel) async {
    final e = await appel();
    if (_actif) state = AsyncData(e);
  }

  Future<void> lancer(String preparationId, int quantite) =>
      _appliquer(() => _repo.lancer(preparationId, quantite, restaurantId: arg));

  Future<void> retirer(String preparationId, int nombre) =>
      _appliquer(() => _repo.retirer(preparationId, nombre, restaurantId: arg));

  Future<void> corriger(String preparationId, int quantite) =>
      _appliquer(() => _repo.corriger(preparationId, quantite, restaurantId: arg));
}

final configMiseEnPlaceProvider = FutureProvider.autoDispose.family<ConfigMiseEnPlace, String?>(
  (ref, restaurantId) => ref.watch(miseEnPlaceRepositoryProvider).config(restaurantId: restaurantId),
);

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/errors/failures.dart';
import '../../serveuse/presentation/controllers/prise_commande_providers.dart';
import '../../serveuse/presentation/controllers/suggestion_providers.dart';
import '../data/defis_repository.dart';
import '../domain/defi.dart';
import 'annonces_defis.dart';

final defisRepositoryProvider = Provider<DefisRepository>(
  (ref) => DefisRepository(ref.watch(supabaseClientProvider)),
);

/// true si l'erreur vient de la base pas encore mise à jour (migration 092).
bool baseDefisAbsente(Object? e) => e is ServeurFailure && e.message.contains('Fonctions SQL absentes');

/// Défis du jour de l'employé connecté. Relu quand ses commandes changent
/// (une vente fait avancer le défi) et toutes les 30 s (nouveau défi créé
/// par le gérant). En cas d'erreur, l'écran de commande n'affiche rien.
final mesDefisProvider = AsyncNotifierProvider.autoDispose<MesDefisController, MesDefis>(MesDefisController.new);

class MesDefisController extends AutoDisposeAsyncNotifier<MesDefis> {
  static const intervalle = Duration(seconds: 30);

  DefisRepository get _repo => ref.read(defisRepositoryProvider);

  @override
  Future<MesDefis> build() async {
    ref.watch(mesCommandesProvider.select((e) => signatureCommandes(e.valueOrNull)));
    final minuteur = Timer.periodic(intervalle, (_) => rafraichir());
    ref.onDispose(minuteur.cancel);
    try {
      return await _repo.mesDefis();
    } catch (e) {
      debugPrint('défis : $e');
      return state.valueOrNull ?? MesDefis.vide;
    }
  }

  Future<void> rafraichir() async {
    try {
      final d = await _repo.mesDefis();
      state = AsyncData(d);
    } catch (e) {
      debugPrint('défis : $e');
    }
  }

  /// Marque le gain comme collecté (tout de suite à l'écran, puis en base).
  Future<void> collecter(String defiId) async {
    final actuel = state.valueOrNull;
    if (actuel != null) {
      state = AsyncData(actuel.copieAvec(defis: [
        for (final d in actuel.defis) d.id == defiId ? d.copieAvec(vu: true) : d,
      ]));
    }
    try {
      await _repo.collecter(defiId);
    } catch (e) {
      debugPrint('collecter défi : $e');
    }
  }
}

/// Horloge des comptes à rebours (toutes les 15 s).
final horlogeDefisProvider = StreamProvider.autoDispose<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(seconds: 15), (_) => DateTime.now());
});

/// Heure de référence (serveur) pour les défis.
final maintenantDefisProvider = Provider.autoDispose<DateTime>((ref) {
  final appareil = ref.watch(horlogeDefisProvider).valueOrNull ?? DateTime.now();
  final defis = ref.watch(mesDefisProvider).valueOrNull;
  return defis?.maintenant(appareil) ?? appareil;
});

/// Produits qui font avancer un défi en cours (pastille sur les tuiles).
final produitsEnDefiProvider = Provider.autoDispose<Map<String, Defi>>((ref) {
  final defis = ref.watch(mesDefisProvider).valueOrNull;
  if (defis == null || !defis.eligible) return const {};
  return defis.produitsEnDefi(ref.watch(maintenantDefisProvider));
});

final annoncesDefisProvider = Provider<AnnoncesDefis>(
  (ref) => AnnoncesDefis(ref.watch(sharedPreferencesProvider)),
);

// ─────────────────────────────────────────────────────────────────────────────
// Gérant / admin
// ─────────────────────────────────────────────────────────────────────────────

/// Jour affiché dans la section « Défis » (null = aujourd'hui).
final jourDefisEquipeProvider = StateProvider.autoDispose<DateTime?>((ref) => null);

/// Défis du jour de l'établissement (null = le sien), relus toutes les 30 s.
final defisEquipeProvider =
    AsyncNotifierProvider.autoDispose.family<DefisEquipeController, DefisEquipeJour, String?>(
  DefisEquipeController.new,
);

class DefisEquipeController extends AutoDisposeFamilyAsyncNotifier<DefisEquipeJour, String?> {
  DefisRepository get _repo => ref.read(defisRepositoryProvider);

  @override
  Future<DefisEquipeJour> build(String? restaurantId) async {
    final jour = ref.watch(jourDefisEquipeProvider);
    final minuteur = Timer.periodic(const Duration(seconds: 30), (_) => rafraichir());
    ref.onDispose(minuteur.cancel);
    return _repo.defisEquipe(jour: jour, restaurantId: restaurantId);
  }

  Future<void> rafraichir() async {
    try {
      state = AsyncData(await _repo.defisEquipe(jour: ref.read(jourDefisEquipeProvider), restaurantId: arg));
    } on Failure catch (e, pile) {
      if (!state.hasValue) state = AsyncError(e, pile);
    }
  }

  Future<void> creer(NouveauDefi d) async {
    await _repo.creer(d, restaurantId: arg);
    await rafraichir();
  }

  Future<void> arreter(String defiId) async {
    await _repo.arreter(defiId, restaurantId: arg);
    await rafraichir();
  }

  /// Défi permanent : pause, reprendre ou supprimer.
  Future<void> gererQuotidien(String id, String action) async {
    await _repo.gererQuotidien(id, action, restaurantId: arg);
    await rafraichir();
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/errors/failures.dart';
import '../data/stock_cuisine_repository.dart';
import '../domain/stock_cuisine.dart';

final stockCuisineRepositoryProvider = Provider<StockCuisineRepository>(
  (ref) => StockCuisineRepository(ref.watch(supabaseClientProvider)),
);

/// true si l'erreur vient de la base pas encore mise à jour (migration 090).
bool baseStockAbsente(Object? e) => e is ServeurFailure && e.message.contains('Fonctions SQL absentes');

/// Établissement suivi dans l'écran gérant / admin (null = le sien).
final restaurantStockProvider = StateProvider.autoDispose<String?>((ref) => null);

/// État des stocks, relu toutes les minutes : c'est ce qui déclenche la
/// sonnerie aux heures de contrôle et selon les commandes qui arrivent.
final etatStockCuisineProvider =
    AsyncNotifierProvider.autoDispose.family<EtatStockCuisineController, EtatStockCuisine, String?>(
  EtatStockCuisineController.new,
);

class EtatStockCuisineController extends AutoDisposeFamilyAsyncNotifier<EtatStockCuisine, String?> {
  static const intervalle = Duration(minutes: 1);

  StockCuisineRepository get _repo => ref.read(stockCuisineRepositoryProvider);

  @override
  Future<EtatStockCuisine> build(String? restaurantId) async {
    final minuteur = Timer.periodic(intervalle, (_) => rafraichir());
    ref.onDispose(minuteur.cancel);
    return _repo.etat(restaurantId: restaurantId);
  }

  /// Relecture silencieuse ; en cas d'échec, garde l'affichage actuel.
  Future<void> rafraichir() async {
    try {
      final e = await _repo.etat(restaurantId: arg);
      state = AsyncData(e);
    } on Failure catch (e, pile) {
      if (!state.hasValue) state = AsyncError(e, pile);
    }
  }

  Future<EtatStockCuisine> declarer(Map<String, Object> releves) async {
    final e = await _repo.declarer(releves, restaurantId: arg);
    state = AsyncData(e);
    return e;
  }
}

final configStockCuisineProvider = FutureProvider.autoDispose.family<ConfigStockCuisine, String?>(
  (ref, restaurantId) => ref.watch(stockCuisineRepositoryProvider).config(restaurantId: restaurantId),
);

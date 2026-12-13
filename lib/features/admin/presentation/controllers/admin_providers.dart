import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../domain/entities/admin_entities.dart';

final etablissementsProvider = FutureProvider.autoDispose<List<Etablissement>>(
  (ref) => ref.watch(adminRepositoryProvider).etablissements(),
);

/// Établissement filtré (null = tous, vue consolidée).
final filtreEtablissementProvider = StateProvider.autoDispose<String?>((ref) => null);

/// Configuration de la période d'analyse de la performance.
final configPeriodeProvider = StateProvider.autoDispose<ConfigPeriode>(
  (ref) => ConfigPeriode.jours(30, libelle: '1 mois'),
);

/// Part de la capacité d'épargne à mettre de côté (%).
final tauxEpargneProvider = StateProvider.autoDispose<int>((ref) => 30);

final performanceProvider = FutureProvider.autoDispose<Performance>((ref) {
  final config = ref.watch(configPeriodeProvider);
  return ref.watch(adminRepositoryProvider).performancePlage(
    ref.watch(filtreEtablissementProvider),
    config.debut,
    config.fin,
    debutComp: config.debutComp,
    finComp: config.finComp,
  );
});

final previsionsProvider = FutureProvider.autoDispose<Previsions>(
  (ref) => ref.watch(adminRepositoryProvider).previsions(ref.watch(filtreEtablissementProvider)),
);

final chargesProvider = FutureProvider.autoDispose<List<Charge>>(
  (ref) => ref.watch(adminRepositoryProvider).charges(ref.watch(filtreEtablissementProvider)),
);

final planEpargneProvider = FutureProvider.autoDispose<PlanEpargne>((ref) => ref
    .watch(adminRepositoryProvider)
    .planEpargne(ref.watch(filtreEtablissementProvider), ref.watch(tauxEpargneProvider)));

/// Actions de l'admin ; chaque action rafraîchit les vues concernées.
/// (Pas d'autoDispose : une action lancée depuis un dialogue doit aboutir.)
final actionsAdminProvider = Provider<ActionsAdmin>((ref) => ActionsAdmin(ref));

class ActionsAdmin {
  ActionsAdmin(this._ref);

  final Ref _ref;

  void _actualiser() {
    _ref.invalidate(chargesProvider);
    _ref.invalidate(previsionsProvider);
    _ref.invalidate(planEpargneProvider);
    _ref.invalidate(performanceProvider);
  }

  Future<T> _puis<T>(Future<T> Function() action) async {
    try {
      return await action();
    } finally {
      _actualiser();
    }
  }

  Future<void> enregistrerCharge(Charge c) =>
      _puis(() => _ref.read(adminRepositoryProvider).enregistrerCharge(c));

  Future<void> payerCharge(Charge c) => _puis(() => _ref.read(adminRepositoryProvider).payerCharge(c.id!));

  Future<void> supprimerCharge(Charge c) =>
      _puis(() => _ref.read(adminRepositoryProvider).supprimerCharge(c.id!));

  Future<int> reconduireCharges(String? restaurantId) =>
      _puis(() => _ref.read(adminRepositoryProvider).reconduireCharges(restaurantId));

  Future<void> enregistrerEpargne(String restaurantId, int montant, String? motif) =>
      _puis(() => _ref.read(adminRepositoryProvider).enregistrerEpargne(restaurantId, montant, motif));

  Future<String> creerRestaurant(String nom, {String? telephone, String? adresse}) async {
    final id = await _ref.read(adminRepositoryProvider)
        .creerRestaurant(nom, telephone: telephone, adresse: adresse);
    _ref.invalidate(etablissementsProvider);
    return id;
  }

  Future<void> archiverRestaurant(String id) async {
    await _ref.read(adminRepositoryProvider).archiverRestaurant(id);
    _ref.invalidate(etablissementsProvider);
  }

  Future<void> restaurerRestaurant(String id) async {
    await _ref.read(adminRepositoryProvider).restaurerRestaurant(id);
    _ref.invalidate(etablissementsProvider);
  }

  Future<void> supprimerRestaurant(String id) async {
    await _ref.read(adminRepositoryProvider).supprimerRestaurant(id);
    _ref.invalidate(etablissementsProvider);
  }
}

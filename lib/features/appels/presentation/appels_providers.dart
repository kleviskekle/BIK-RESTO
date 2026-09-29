import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../shared/domain/evenement_temps_reel.dart';
import '../../auth/presentation/controllers/session_controller.dart';
import '../data/appels_repository_impl.dart';
import '../domain/appels.dart';

final appelsRepositoryProvider = Provider<AppelsRepository>(
  (ref) => AppelsRepositoryImpl(ref.watch(supabaseClientProvider)),
);

/// Dernière confirmation reçue par l'expéditeur (« Awa a vu ton appel ! »).
final confirmationAppelProvider = StateProvider<String?>((ref) => null);

/// Appels de l'employé connecté, tenus à jour en temps réel (Supabase
/// Realtime + actualisation de secours toutes les 20 s). Les mises à jour ne
/// dépendent pas de l'affichage : elles fonctionnent aussi en arrière-plan.
final appelsProvider = AsyncNotifierProvider<AppelsControleur, MesAppels>(AppelsControleur.new);

class AppelsControleur extends AsyncNotifier<MesAppels> {
  Timer? _differe;

  AppelsRepository get _repo => ref.read(appelsRepositoryProvider);

  @override
  Future<MesAppels> build() async {
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    if (session is! EmployeConnecte) return const MesAppels();

    final abonnement = _repo.suivre(session.restaurant.id).listen((e) {
      if (e != EvenementTempsReel.deconnecte) _bientot();
    });
    final secours = Timer.periodic(const Duration(seconds: 20), (_) => actualiser());
    ref.onDispose(() {
      abonnement.cancel();
      secours.cancel();
      _differe?.cancel();
    });
    return _repo.mesAppels();
  }

  void _bientot() {
    _differe?.cancel();
    _differe = Timer(const Duration(milliseconds: 150), actualiser);
  }

  Future<void> actualiser() async {
    try {
      final nouveaux = await _repo.mesAppels();
      _signalerConfirmations(state.valueOrNull, nouveaux);
      state = AsyncData(nouveaux);
    } catch (_) {
      // Réseau indisponible : on garde l'affichage actuel.
    }
  }

  /// Appel envoyé qui vient d'être vu : confirmation pour l'expéditeur.
  void _signalerConfirmations(MesAppels? avant, MesAppels apres) {
    if (avant == null) return;
    final nonVus = {for (final a in avant.envoyes) if (!a.vu) a.id};
    for (final a in apres.envoyes) {
      if (a.vu && nonVus.contains(a.id)) {
        ref.read(confirmationAppelProvider.notifier).state = '${a.correspondantNom} a vu ton appel ! 👍';
      }
    }
  }

  Future<void> envoyer(String destinataireId, String message) async {
    await _repo.envoyer(destinataireId, message);
    await actualiser();
  }

  /// « J'ai vu / J'arrive » : retiré tout de suite de l'écran, puis confirmé au serveur.
  Future<void> accuser(Appel appel) async {
    final actuel = state.valueOrNull;
    if (actuel != null) {
      state = AsyncData(MesAppels(
        recus: [for (final a in actuel.recus) if (a.id != appel.id) a],
        envoyes: actuel.envoyes,
      ));
    }
    try {
      await _repo.accuser(appel.id);
    } finally {
      await actualiser();
    }
  }
}

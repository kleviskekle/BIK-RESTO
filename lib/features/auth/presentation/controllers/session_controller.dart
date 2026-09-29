import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../domain/entities/employe.dart';
import '../../domain/entities/restaurant.dart';

/// État global de l'appareil, qui pilote la navigation.
sealed class EtatSession {
  const EtatSession();
}

/// Aucun employé connecté : écran de connexion (téléphone + PIN).
class EmployeDeconnecte extends EtatSession {
  const EmployeDeconnecte();
}

/// Employé connecté ; son établissement vient de son compte.
class EmployeConnecte extends EtatSession {
  const EmployeConnecte(this.employe, this.restaurant);
  final Employe employe;
  final Restaurant restaurant;
}

final sessionControllerProvider =
    AsyncNotifierProvider<SessionController, EtatSession>(SessionController.new);

class SessionController extends AsyncNotifier<EtatSession> {
  @override
  Future<EtatSession> build() async {
    final repo = ref.read(authRepositoryProvider);
    await repo.assurerSessionAppareil();
    final session = await repo.employeCourant();
    return session == null ? const EmployeDeconnecte() : EmployeConnecte(session.employe, session.restaurant);
  }

  /// Lève une `Failure` si les identifiants sont refusés (affichée par l'écran de connexion).
  Future<void> connecter({required String telephone, required String pin}) async {
    final session = await ref.read(connexionParTelephoneProvider)(telephone: telephone, pin: pin);
    state = AsyncData(EmployeConnecte(session.employe, session.restaurant));
  }

  Future<void> deconnecter() async {
    try {
      await ref.read(authRepositoryProvider).deconnexion();
    } finally {
      // Même hors ligne, on revient à l'écran de connexion : la session
      // serveur expirera d'elle-même.
      state = const AsyncData(EmployeDeconnecte());
    }
  }
}

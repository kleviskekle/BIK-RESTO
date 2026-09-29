import '../entities/employe.dart';
import '../entities/restaurant.dart';

/// Employé authentifié et son établissement (lu depuis son compte).
typedef SessionEmploye = ({Employe employe, Restaurant restaurant});

/// Contrat d'authentification. Toutes les méthodes lèvent une `Failure`
/// (cf. core/errors/failures.dart) en cas d'erreur.
abstract interface class AuthRepository {
  /// Garantit une session Supabase pour cet appareil (session anonyme).
  Future<void> assurerSessionAppareil();

  /// Connexion par numéro de téléphone + code PIN, validés par le serveur.
  Future<SessionEmploye> connexionTelephone({required String telephone, required String pin});

  /// Employé encore connecté sur cet appareil (session de moins de 12 h).
  Future<SessionEmploye?> employeCourant();

  Future<void> deconnexion();
}

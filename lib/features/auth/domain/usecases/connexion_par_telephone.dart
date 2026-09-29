import '../../../../core/config/app_constants.dart';
import '../../../../core/errors/failures.dart';
import '../entities/role_employe.dart';
import '../repositories/auth_repository.dart';

class RoleNonAutoriseFailure extends Failure {
  const RoleNonAutoriseFailure() : super("Votre rôle n'est pas configuré. Contactez le manager.");
}

class PinInvalideFailure extends Failure {
  const PinInvalideFailure()
      : super('Le code PIN doit contenir ${AppConstants.pinMin} à ${AppConstants.pinMax} chiffres.');
}

class TelephoneInvalideFailure extends Failure {
  const TelephoneInvalideFailure()
      : super('Le numéro de téléphone doit contenir ${AppConstants.longueurTelephone} chiffres.');
}

/// Numéro de téléphone réduit à ses chiffres (« 70 00-00.01 » -> « 70000001 »),
/// comme en base (fonction SQL normaliser_telephone).
String normaliserTelephone(String saisie) => saisie.replaceAll(RegExp(r'[^0-9]'), '');

bool telephoneValide(String saisie) => normaliserTelephone(saisie).length == AppConstants.longueurTelephone;

bool pinValide(String pin) =>
    RegExp('^[0-9]{${AppConstants.pinMin},${AppConstants.pinMax}}\$').hasMatch(pin);

/// Vérifie le format du téléphone et du PIN, les fait valider par le serveur
/// et refuse les comptes sans rôle exploitable.
class ConnexionParTelephone {
  const ConnexionParTelephone(this._repository);

  final AuthRepository _repository;

  Future<SessionEmploye> call({required String telephone, required String pin}) async {
    if (!telephoneValide(telephone)) throw const TelephoneInvalideFailure();
    if (!pinValide(pin)) throw const PinInvalideFailure();

    final session = await _repository.connexionTelephone(telephone: normaliserTelephone(telephone), pin: pin);

    if (session.employe.role == RoleEmploye.inconnu) {
      await _repository.deconnexion();
      throw const RoleNonAutoriseFailure();
    }
    return session;
  }
}

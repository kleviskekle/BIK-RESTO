import '../../../../core/errors/executer_requete.dart';
import '../../../../core/errors/failures.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_datasource.dart';
import '../models/employe_model.dart';

class AuthRepositoryImpl implements AuthRepository {
  const AuthRepositoryImpl({required AuthRemoteDataSource remote}) : _remote = remote;

  final AuthRemoteDataSource _remote;

  @override
  Future<void> assurerSessionAppareil() => executerRequete(_remote.assurerSessionAnonyme);

  @override
  Future<SessionEmploye> connexionTelephone({required String telephone, required String pin}) =>
      executerRequete(() async {
        final r = await _remote.connexionTelephone(telephone: telephone, pin: pin);
        if (r['succes'] == true) {
          return EmployeModel.session(Map<String, dynamic>.from(r['employe'] as Map));
        }
        throw switch (r['erreur']) {
          'IDENTIFIANTS_INCORRECTS' => const IdentifiantsIncorrectsFailure(),
          'COMPTE_BLOQUE' => CompteBloqueFailure(r['secondes_restantes'] as int? ?? 300),
          _ => const ServeurFailure(),
        };
      });

  @override
  Future<SessionEmploye?> employeCourant() => executerRequete(() async {
        final json = await _remote.employeCourant();
        return json == null ? null : EmployeModel.session(json);
      });

  @override
  Future<void> deconnexion() => executerRequete(_remote.deconnexionEmploye);
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/errors/failures.dart';
import 'package:resto_manager/core/router/app_router.dart';
import 'package:resto_manager/core/utils/fcfa.dart';
import 'package:resto_manager/features/auth/domain/entities/employe.dart';
import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/features/auth/domain/entities/role_employe.dart';
import 'package:resto_manager/features/auth/domain/repositories/auth_repository.dart';
import 'package:resto_manager/features/auth/domain/usecases/connexion_par_telephone.dart';
import 'package:resto_manager/features/auth/presentation/controllers/session_controller.dart';

const _resto = Restaurant(id: 'r1', nom: 'Maquis Central');

Employe _employe(RoleEmploye role) => Employe(id: 'e1', nom: 'Awa Diallo', role: role, restaurantId: 'r1');

class _FauxRepository implements AuthRepository {
  _FauxRepository(this.reponse);

  final Employe reponse;
  bool deconnecte = false;
  final appels = <(String, String)>[];

  @override
  Future<SessionEmploye> connexionTelephone({required String telephone, required String pin}) async {
    appels.add((telephone, pin));
    if (telephone != '70000001' || pin != '1234') throw const IdentifiantsIncorrectsFailure();
    return (employe: reponse, restaurant: _resto);
  }

  @override
  Future<void> deconnexion() async => deconnecte = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('RoleEmploye.depuisBase', () {
    test('reconnaît les variantes courantes', () {
      expect(RoleEmploye.depuisBase('Serveuse'), RoleEmploye.serveuse);
      expect(RoleEmploye.depuisBase('serveur'), RoleEmploye.serveuse);
      expect(RoleEmploye.depuisBase('cuisinier'), RoleEmploye.cuisine);
      expect(RoleEmploye.depuisBase('Gérant'), RoleEmploye.manager);
      expect(RoleEmploye.depuisBase('manager'), RoleEmploye.manager);
      expect(RoleEmploye.depuisBase('admin'), RoleEmploye.admin);
      expect(RoleEmploye.depuisBase('brochettier'), RoleEmploye.brochettier);
      expect(RoleEmploye.depuisBase(null), RoleEmploye.inconnu);
      expect(RoleEmploye.depuisBase('plongeur'), RoleEmploye.inconnu);
    });
  });

  group('redirection', () {
    test('pendant le chargement, reste sur /', () {
      expect(redirection(const AsyncLoading(), '/manager'), Routes.chargement);
    });

    test('employé déconnecté -> écran de connexion (téléphone + PIN), y compris l’ancien choix d’établissement',
        () {
      expect(redirection(const AsyncData(EmployeDeconnecte()), '/admin'), Routes.connexion);
      expect(redirection(const AsyncData(EmployeDeconnecte()), '/'), Routes.connexion);
      expect(redirection(const AsyncData(EmployeDeconnecte()), '/configuration'), Routes.connexion);
    });

    test("une serveuse ne peut pas ouvrir l'interface manager", () {
      final s = AsyncData<EtatSession>(EmployeConnecte(_employe(RoleEmploye.serveuse), _resto));
      expect(redirection(s, Routes.manager), Routes.serveuse);
      expect(redirection(s, Routes.serveuse), isNull);
    });

    test('le brochettier : préparation et vente au grill, pas le manager', () {
      final s = AsyncData<EtatSession>(EmployeConnecte(_employe(RoleEmploye.brochettier), _resto));
      expect(redirection(s, Routes.cuisine), isNull);
      expect(redirection(s, Routes.serveuse), isNull);
      expect(redirection(s, Routes.manager), Routes.cuisine);
      expect(redirection(s, Routes.connexion), Routes.cuisine);
    });

    test('chemin vide ou inconnu : jamais d’erreur, redirection propre', () {
      final serveuse = AsyncData<EtatSession>(EmployeConnecte(_employe(RoleEmploye.serveuse), _resto));
      expect(redirection(serveuse, null), Routes.serveuse);
      expect(redirection(serveuse, ''), Routes.serveuse);
      expect(redirection(serveuse, '/nimporte-quoi'), Routes.serveuse);
      expect(redirection(const AsyncData(EmployeDeconnecte()), null), Routes.connexion);
      expect(redirection(const AsyncData(EmployeDeconnecte()), Routes.login), Routes.connexion);
      expect(redirection(const AsyncLoading(), null), isNull); // déjà sur la page de chargement
      expect(redirection(AsyncError<EtatSession>(Exception('réseau'), StackTrace.empty), Routes.admin),
          Routes.chargement);
    });

    test('rôle inconnu : retour immédiat à la connexion par PIN, sans erreur', () {
      final s = AsyncData<EtatSession>(EmployeConnecte(_employe(RoleEmploye.inconnu), _resto));
      expect(redirection(s, Routes.manager), Routes.connexion);
      expect(redirection(s, Routes.connexion), isNull);
      expect(redirection(s, null), Routes.connexion);
    });

    test("l'admin accède à toutes les interfaces", () {
      final s = AsyncData<EtatSession>(EmployeConnecte(_employe(RoleEmploye.admin), _resto));
      for (final r in [Routes.serveuse, Routes.cuisine, Routes.manager, Routes.admin]) {
        expect(redirection(s, r), isNull);
      }
    });
  });

  group('ConnexionParTelephone', () {
    test('refuse un PIN ou un numéro mal formé sans appeler le serveur', () async {
      final repo = _FauxRepository(_employe(RoleEmploye.serveuse));
      final uc = ConnexionParTelephone(repo);
      await expectLater(uc(telephone: '70000001', pin: '12a4'), throwsA(isA<PinInvalideFailure>()));
      await expectLater(uc(telephone: '70000001', pin: '123'), throwsA(isA<PinInvalideFailure>()));
      await expectLater(uc(telephone: '70000001', pin: '1234567'), throwsA(isA<PinInvalideFailure>()));
      await expectLater(uc(telephone: '07 00', pin: '1234'), throwsA(isA<TelephoneInvalideFailure>()));
      await expectLater(uc(telephone: '700000012', pin: '1234'), throwsA(isA<TelephoneInvalideFailure>())); // 9 chiffres
      expect(repo.appels, isEmpty);
    });

    test('numéro normalisé (espaces, tirets) avant l’envoi ; PIN de 4 à 6 chiffres', () async {
      final repo = _FauxRepository(_employe(RoleEmploye.serveuse));
      final s = await ConnexionParTelephone(repo)(telephone: '70 00-00.01', pin: '1234');
      expect(repo.appels, [('70000001', '1234')]);
      expect(s.employe.role, RoleEmploye.serveuse);
      expect(s.restaurant.nom, 'Maquis Central');
      expect(pinValide('123456'), isTrue);
      expect(pinValide('12345'), isTrue);
    });

    test('identifiants refusés : même erreur pour un numéro inconnu ou un PIN faux', () async {
      final uc = ConnexionParTelephone(_FauxRepository(_employe(RoleEmploye.serveuse)));
      await expectLater(uc(telephone: '70000001', pin: '0000'), throwsA(isA<IdentifiantsIncorrectsFailure>()));
      await expectLater(uc(telephone: '79999999', pin: '1234'), throwsA(isA<IdentifiantsIncorrectsFailure>()));
    });

    test('déconnecte un employé sans rôle reconnu', () async {
      final repo = _FauxRepository(_employe(RoleEmploye.inconnu));
      await expectLater(
        ConnexionParTelephone(repo)(telephone: '70000001', pin: '1234'),
        throwsA(isA<RoleNonAutoriseFailure>()),
      );
      expect(repo.deconnecte, isTrue);
    });

    test('rôles attribuables : le manager gère service et préparation, l’admin tout', () {
      expect(RoleEmploye.attribuablesPar(RoleEmploye.manager),
          [RoleEmploye.serveuse, RoleEmploye.cuisine, RoleEmploye.brochettier]);
      expect(RoleEmploye.attribuablesPar(RoleEmploye.admin), contains(RoleEmploye.manager));
      expect(RoleEmploye.attribuablesPar(RoleEmploye.serveuse), isEmpty);
      expect(RoleEmploye.cuisine.code, 'cuisinier');
    });
  });

  test('formatage FCFA', () {
    expect(Fcfa.formater(12500), '12 500 FCFA');
  });
}

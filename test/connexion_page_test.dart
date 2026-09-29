import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/di/providers.dart';
import 'package:resto_manager/core/errors/failures.dart';
import 'package:resto_manager/core/theme/app_theme.dart';
import 'package:resto_manager/features/auth/domain/entities/employe.dart';
import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/features/auth/domain/entities/role_employe.dart';
import 'package:resto_manager/features/auth/domain/repositories/auth_repository.dart';
import 'package:resto_manager/features/auth/presentation/controllers/session_controller.dart';
import 'package:resto_manager/features/auth/presentation/pages/connexion_page.dart';

class _Repo implements AuthRepository {
  int echecs = 0;

  @override
  Future<void> assurerSessionAppareil() async {}

  @override
  Future<SessionEmploye?> employeCourant() async => null;

  @override
  Future<SessionEmploye> connexionTelephone({required String telephone, required String pin}) async {
    if (telephone == '70000001' && pin == '1111') {
      return (
        employe: const Employe(id: 'e1', nom: 'Awa Serveuse', role: RoleEmploye.serveuse, restaurantId: 'r1'),
        restaurant: const Restaurant(id: 'r1', nom: 'Maquis Demo'),
      );
    }
    echecs++;
    if (echecs >= 3) throw const CompteBloqueFailure(90);
    throw const IdentifiantsIncorrectsFailure();
  }

  @override
  Future<void> deconnexion() async {}
}

void main() {
  testWidgets('connexion par téléphone + PIN : pas de liste de profils, erreurs, blocage, succès', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final conteneur = ProviderContainer(overrides: [authRepositoryProvider.overrideWithValue(_Repo())]);
    addTearDown(conteneur.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: conteneur,
      child: MaterialApp(theme: AppTheme.clair(), home: const ConnexionPage()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Qui êtes-vous ?'), findsNothing);
    // Identité : logo « BIK Resto », signature, pied de page complet
    expect(find.byKey(const ValueKey('marque-bik')), findsOneWidget);
    expect(find.byKey(const ValueKey('logo-bik')), findsOneWidget); // logo officiel « Monolith B »
    expect(find.text('Business Intelligence By Klevis'), findsOneWidget);
    expect(find.text('BIK Resto — Business Intelligence By Klevis · v0.1.0'), findsOneWidget);
    expect(find.text('Numéro de téléphone'), findsOneWidget);
    expect(find.text('Code PIN'), findsOneWidget);
    Finder bouton() => find.widgetWithText(FilledButton, 'Se connecter');
    expect(tester.widget<FilledButton>(bouton()).onPressed, isNull); // saisie incomplète

    // Mauvais PIN : message neutre, PIN effacé
    await tester.enterText(find.byKey(const ValueKey('champ-telephone')), '70000001');
    await tester.enterText(find.byKey(const ValueKey('champ-pin')), '9999');
    await tester.pump();
    expect(tester.widget<FilledButton>(bouton()).onPressed, isNotNull);
    await tester.tap(bouton());
    await tester.pumpAndSettle();
    expect(find.text('Numéro de téléphone ou code PIN incorrect.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('champ-pin'))).controller!.text, isEmpty);

    // Bon identifiant : session ouverte avec l'établissement du compte
    await tester.enterText(find.byKey(const ValueKey('champ-pin')), '1111');
    await tester.pump();
    await tester.tap(bouton());
    await tester.pumpAndSettle();
    final etat = conteneur.read(sessionControllerProvider).valueOrNull;
    expect(etat, isA<EmployeConnecte>());
    expect((etat as EmployeConnecte).restaurant.nom, 'Maquis Demo');
    expect(tester.takeException(), isNull);
  });

  testWidgets('trop d’essais : compte à rebours et bouton désactivé', (tester) async {
    final conteneur = ProviderContainer(overrides: [authRepositoryProvider.overrideWithValue(_Repo()..echecs = 2)]);
    addTearDown(conteneur.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: conteneur,
      child: MaterialApp(theme: AppTheme.clair(), home: const ConnexionPage()),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('champ-telephone')), '70000009');
    await tester.enterText(find.byKey(const ValueKey('champ-pin')), '1234');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Se connecter'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Trop de tentatives. Réessayez dans 1 min'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('champ-pin')), '1234');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Se connecter')).onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

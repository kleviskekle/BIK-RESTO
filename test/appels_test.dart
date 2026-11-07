import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/notifications/alertes_sonores.dart';
import 'package:resto_manager/core/theme/app_theme.dart';
import 'package:resto_manager/features/appels/domain/appels.dart';
import 'package:resto_manager/features/appels/presentation/appels_providers.dart';
import 'package:resto_manager/features/appels/presentation/couche_appels.dart';
import 'package:resto_manager/features/appels/presentation/panneau_appels.dart';
import 'package:resto_manager/features/auth/domain/entities/employe.dart';
import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/features/auth/domain/entities/role_employe.dart';
import 'package:resto_manager/features/auth/presentation/controllers/session_controller.dart';
import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';

class _Session extends SessionController {
  _Session(this.role);
  final RoleEmploye role;
  @override
  Future<EtatSession> build() async => EmployeConnecte(
        Employe(id: 'moi', nom: 'Koffi Cuisine', role: role, restaurantId: 'r'),
        const Restaurant(id: 'r', nom: 'Maquis Demo'),
      );
}

class _Sons implements AlertesSonores {
  final enBoucle = <Object>{};
  final sonsJoues = <SonAlerte>[];
  @override
  Future<void> bip() async {}
  @override
  Future<void> sonnerie() async {}
  @override
  Future<void> vibrer() async {}
  @override
  Future<void> demarrerAlerteContinue(Object source, SonAlerte son) async {
    enBoucle.add(source);
    sonsJoues.add(son);
  }

  @override
  Future<void> arreterAlerte(Object source) async => enBoucle.remove(source);

  @override
  void notifier({required String titre, String? corps}) {}

  @override
  Future<void> demanderPermissionNotifications() async {}
}

class _Repo implements AppelsRepository {
  final flux = StreamController<EvenementTempsReel>.broadcast();
  MesAppels etat = const MesAppels();
  final accuses = <String>[];
  final envoyes = <(String, String)>[];
  bool refuser = false;

  @override
  Future<List<MembreAppel>> annuaire() async => const [
        MembreAppel(id: 'f', nom: 'Fatou Manager', role: RoleEmploye.manager, poste: null, enService: true),
        MembreAppel(id: 'a', nom: 'Awa Serveuse', role: RoleEmploye.serveuse, poste: null, enService: true),
        MembreAppel(id: 's', nom: 'Seydou Brochettier', role: RoleEmploye.brochettier, poste: 'grill', enService: false),
      ];

  @override
  Future<void> envoyer(String destinataireId, String message) async {
    if (refuser) throw Exception('non');
    envoyes.add((destinataireId, message));
  }

  @override
  Future<MesAppels> mesAppels() async => etat;

  @override
  Future<void> accuser(String appelId) async {
    accuses.add(appelId);
    etat = MesAppels(recus: [for (final a in etat.recus) if (a.id != appelId) a], envoyes: etat.envoyes);
  }

  @override
  Stream<EvenementTempsReel> suivre(String restaurantId) => flux.stream;
}

Appel _appel(String id, {DateTime? vu, String nom = 'Awa Serveuse', RoleEmploye role = RoleEmploye.serveuse}) => Appel(
      id: id,
      message: 'Besoin d’un coup de main en salle',
      creeLe: DateTime(2026, 9, 28, 20, 30),
      vuLe: vu,
      correspondantId: 'x',
      correspondantNom: nom,
      correspondantRole: role,
    );

Future<void> _afficher(WidgetTester tester, _Repo repo, _Sons sons, RoleEmploye role, Widget accueil) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sessionControllerProvider.overrideWith(() => _Session(role)),
      appelsRepositoryProvider.overrideWithValue(repo),
      alertesSonoresProvider.overrideWithValue(sons),
    ],
    child: MaterialApp(
      theme: AppTheme.clair(),
      builder: (_, enfant) => CoucheAppels(child: enfant!),
      home: accueil,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('appel reçu : alerte plein écran, sonnerie 5 s, « J’ai vu / J’arrive »', (tester) async {
    final repo = _Repo();
    final sons = _Sons();
    await _afficher(tester, repo, sons, RoleEmploye.cuisine, const Scaffold(body: Text('Écran cuisine')));
    expect(find.byKey(const ValueKey('titre-appel')), findsNothing);

    // Awa appelle : arrivée en temps réel
    repo.etat = MesAppels(recus: [_appel('ap1')]);
    repo.flux.add(EvenementTempsReel.changement);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('APPEL DE : Awa Serveuse (Service)'), findsOneWidget);
    expect(find.text('« Besoin d’un coup de main en salle »'), findsOneWidget);
    expect(sons.sonsJoues, [SonAlerte.appel]);
    expect(sons.enBoucle, isNotEmpty);

    // Sonnerie limitée à 5 secondes
    await tester.pump(CoucheAppels.dureeSonnerie + const Duration(milliseconds: 100));
    expect(sons.enBoucle, isEmpty);
    expect(find.byKey(const ValueKey('titre-appel')), findsOneWidget); // l'alerte reste affichée

    await tester.tap(find.byKey(const ValueKey('appel-vu')));
    await tester.pumpAndSettle();
    expect(repo.accuses, ['ap1']);
    expect(find.byKey(const ValueKey('titre-appel')), findsNothing);
    expect(find.text('Écran cuisine'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 25));
  });

  testWidgets('expéditeur : « Awa a vu ton appel ! » dès l’accusé de réception', (tester) async {
    final repo = _Repo()..etat = MesAppels(envoyes: [_appel('e1')]);
    final sons = _Sons();
    await _afficher(tester, repo, sons, RoleEmploye.manager, const Scaffold(body: Text('Tableau de bord')));

    repo.etat = MesAppels(envoyes: [_appel('e1', vu: DateTime(2026, 9, 28, 20, 31))]);
    repo.flux.add(EvenementTempsReel.changement);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Awa Serveuse a vu ton appel ! 👍'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(const ValueKey('confirmation-appel')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 25));
  });

  testWidgets('panneau : destinataires par catégorie, suggestions du rôle, anti-spam 10 s', (tester) async {
    final repo = _Repo();
    final sons = _Sons();
    await _afficher(tester, repo, sons, RoleEmploye.cuisine, const Scaffold(body: PanneauAppels()));

    // Catégories et membres (hors soi)
    expect(find.text('🧑‍💼  Manager / Admin'), findsOneWidget);
    expect(find.text('🍢  Brochettier'), findsOneWidget);
    expect(find.text('💁‍♀️  Serveuses'), findsOneWidget);
    expect(find.text('Seydou Brochettier'), findsOneWidget);
    // Suggestions adaptées à la cuisine
    expect(find.text('Besoin de la serveuse d’urgence'), findsOneWidget);
    expect(find.text('Besoin d’un coup de main en salle'), findsNothing); // suggestion de serveuse

    await tester.tap(find.text('Besoin de la serveuse d’urgence'));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('appeler-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('appeler-a')));
    await tester.pump(); // tap handled + setState(_restant['a'] = 10)
    await tester.pump(); // microtask from await envoyer
    expect(repo.envoyes, [('a', 'Besoin de la serveuse d’urgence')]);
    expect(find.text('10s'), findsOneWidget); // anti-spam : decompte affiche
    await tester.pump(const Duration(seconds: 11));
    expect(find.text('10s'), findsNothing);
    expect(find.text('🔔'), findsNWidgets(3)); // reactivé
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 25));
  });

  test('suggestions selon le rôle', () {
    expect(suggestionsAppel(RoleEmploye.serveuse), contains('Commande prête ?'));
    expect(suggestionsAppel(RoleEmploye.brochettier), contains('Manager demandé en cuisine'));
    expect(suggestionsAppel(RoleEmploye.admin), contains('Rendez-vous au comptoir'));
    expect(CategorieAppel.pour(RoleEmploye.admin), CategorieAppel.direction);
  });
}

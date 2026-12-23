import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/di/providers.dart';
import 'package:resto_manager/core/theme/app_theme.dart';
import 'package:resto_manager/core/utils/dates.dart';
import 'package:resto_manager/features/admin/data/models/admin_models.dart';
import 'package:resto_manager/features/admin/domain/entities/admin_entities.dart';
import 'package:resto_manager/features/admin/domain/repositories/admin_repository.dart';
import 'package:resto_manager/features/admin/presentation/pages/tableau_bord_admin_page.dart';
import 'package:resto_manager/features/admin/presentation/widgets/vue_previsions.dart';
import 'package:resto_manager/features/auth/domain/entities/employe.dart';
import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/features/auth/domain/entities/role_employe.dart';
import 'package:resto_manager/features/auth/presentation/controllers/session_controller.dart';
import 'package:resto_manager/features/mise_en_place/data/mise_en_place_repository.dart';
import 'package:resto_manager/features/mise_en_place/domain/mise_en_place.dart';
import 'package:resto_manager/features/mise_en_place/presentation/mise_en_place_providers.dart';
import 'package:resto_manager/features/mise_en_place/presentation/vue_mise_en_place.dart';

class _FausseSession extends SessionController {
  @override
  Future<EtatSession> build() async => const EmployeConnecte(
        Employe(id: 'a', nom: 'Ibrahim Admin', role: RoleEmploye.admin, restaurantId: 'r1'),
        Restaurant(id: 'r1', nom: 'Maquis Demo'),
      );
}

final _perf = {
  'jours': 7,
  'ca': 120000,
  'ca_precedent': 100000,
  'charges': 50000,
  'charges_non_affectees': 30000,
  'activites': [
    {'activite': 'Fast-Food', 'ca': 80000, 'ca_precedent': 60000, 'articles': 40, 'charges': 20000},
    {'activite': 'Bar', 'ca': 40000, 'ca_precedent': 0, 'articles': 60, 'charges': 0},
  ],
  'par_jour': [
    for (var i = 21; i <= 27; i++) {'jour': '2026-09-${i.toString().padLeft(2, '0')}', 'ca': i * 1000},
  ],
};

final _prev = {
  'echeance': '2026-10-05',
  'moyenne_jour': 17000,
  'jours_historique': 5,
  'semaine': [
    for (var i = 28; i <= 30; i++) {'jour': '2026-09-$i', 'prevu': 15000},
    for (var i = 1; i <= 5; i++) {'jour': '2026-10-0$i', 'prevu': 18000},
  ],
  'mois_realise': 300000,
  'mois_prevu': 351000,
  'ventes_avant_echeance': 117000,
  'charges_avant_echeance': 150000,
  'charges_a_payer': [
    {
      'id': 'c1',
      'libelle': 'Loyer octobre',
      'categorie': 'loyer',
      'montant': 100000,
      'date_echeance': '2026-10-05',
      'restaurant': 'Maquis Demo',
      'en_retard': false,
    },
  ],
};

final _plan = {
  'echeance': '2026-10-05',
  'jours': 8,
  'taux': 30,
  'ventes_prevues': 300000,
  'charges_a_payer': 150000,
  'achats_stock_estimes': 40000,
  'reserve_securite': 30000,
  'capacite': 80000,
  'epargne_conseillee': 24000,
  'semaines': 2,
  'versement_hebdo': 12000,
  'epargne_mois': 10000,
  'epargne_totale': 50000,
  'historique': [
    {
      'id': 'e1',
      'montant': 10000,
      'motif': 'Semaine 39',
      'date': '2026-09-20T10:00:00+00:00',
      'restaurant': 'Maquis Demo'
    },
  ],
};

class _FauxRepo implements AdminRepository {
  final chargesCreees = <Charge>[];
  final versements = <(String, int)>[];

  @override
  Future<List<Etablissement>> etablissements() async => [
        AdminModels.etablissement({
          'id': 'r1',
          'nom': 'Maquis Demo',
          'activites': [
            {'id': 'ff', 'nom': 'Fast-Food'},
          ],
        }),
      ];

  @override
  Future<Performance> performance(String? restaurantId, int jours) async => AdminModels.performance(_perf);

  @override
  Future<Performance> performancePlage(
    String? restaurantId,
    DateTime debut,
    DateTime fin, {
    DateTime? debutComp,
    DateTime? finComp,
  }) async => AdminModels.performance(_perf);

  @override
  Future<Previsions> previsions(String? restaurantId) async => AdminModels.previsions(_prev);

  @override
  Future<List<Charge>> charges(String? restaurantId) async => [
        AdminModels.charge({
          'id': 'c1',
          'restaurant_id': 'r1',
          'restaurant': 'Maquis Demo',
          'categorie': 'loyer',
          'libelle': 'Loyer octobre',
          'montant': 100000,
          'date_echeance': '2026-10-05',
          'est_paye': false,
        }),
      ];

  @override
  Future<void> enregistrerCharge(Charge charge) async => chargesCreees.add(charge);

  @override
  Future<void> payerCharge(String id) async {}

  @override
  Future<void> supprimerCharge(String id) async {}

  @override
  Future<int> reconduireCharges(String? restaurantId) async => 2;

  @override
  Future<PlanEpargne> planEpargne(String? restaurantId, int taux) async => AdminModels.plan(_plan);

  @override
  Future<void> enregistrerEpargne(String restaurantId, int montant, String? motif) async =>
      versements.add((restaurantId, montant));

  @override
  Future<String> creerRestaurant(String nom, {String? telephone, String? adresse}) async => 'new-id';

  @override
  Future<void> archiverRestaurant(String id) async {}

  @override
  Future<void> restaurerRestaurant(String id) async {}

  @override
  Future<void> supprimerRestaurant(String id) async {}

  @override
  Future<Map<String, dynamic>> archiverCommandes({String? restaurantId, int jours = 2}) async => {};

  @override
  Future<Map<String, dynamic>> supprimerHistorique(String restaurantId) async => {};
}

class _FausseMiseEnPlace implements MiseEnPlaceRepository {
  PreparationConfig? enregistre;
  String? restaurantEnregistre = 'aucun';

  @override
  Future<ConfigMiseEnPlace> config({String? restaurantId}) async => ConfigMiseEnPlace.depuisJson({
        'restaurant_id': 'r1',
        'preparations': [
          {
            'id': 'p1', 'nom': 'Shawarma', 'actif': true, 'horizon_min': 45, 'conservation_min': 90,
            'part_pct': 80, 'lot_min': 2, 'lot_max': 6, 'relance': 1, 'seuil_creux': 2,
            'heure_debut': '12:00', 'derniere_proposition': '22:30',
            'produits': [
              {'produit_id': 'a', 'nom': 'SHAWARMA', 'portions': 1},
            ],
            'lots_du_jour': [],
          },
        ],
        'produits': [
          {'id': 'a', 'nom': 'SHAWARMA', 'activite': 'RESTAURANT', 'poste': 'cuisine'},
        ],
      });

  @override
  Future<void> enregistrer(PreparationConfig p, {String? restaurantId}) async {
    enregistre = p;
    restaurantEnregistre = restaurantId;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_FauxRepo> _afficher(WidgetTester tester, Size taille, {MiseEnPlaceRepository? miseEnPlace}) async {
  tester.view.physicalSize = taille;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = _FauxRepo();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sessionControllerProvider.overrideWith(_FausseSession.new),
      adminRepositoryProvider.overrideWithValue(repo),
      if (miseEnPlace != null) miseEnPlaceRepositoryProvider.overrideWithValue(miseEnPlace),
    ],
    child: MaterialApp(theme: AppTheme.clair(), home: const TableauBordAdminPage()),
  ));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  group('Calculs', () {
    test('évolution en %', () {
      expect(evolution(120, 100), 20);
      expect(evolution(80, 100), -20);
      expect(evolution(50, 0), isNull);
    });

    test('performance : résultat et marge par activité', () {
      final p = AdminModels.performance(_perf);
      expect(p.resultat, 70000);
      expect(p.evolutionPct, 20);
      expect(p.activites.first.marge, 60000);
      expect(p.activites.last.evolutionPct, isNull);
    });

    test('prévisions : manque avant l’échéance et fiabilité', () {
      final p = AdminModels.previsions(_prev);
      expect(p.soldeAvantEcheance, -33000);
      expect(p.historiqueFaible, isTrue);
      expect(p.echeance, DateTime(2026, 10, 5));
    });

    test('charge en retard', () {
      final c = Charge(
        restaurantId: 'r',
        categorie: CategorieCharge.salaire,
        libelle: 'Salaires',
        montant: 1,
        dateEcheance: DateTime(2026, 9, 5),
      );
      expect(c.enRetard(DateTime(2026, 9, 27)), isTrue);
      expect(c.enRetard(DateTime(2026, 9, 5)), isFalse);
    });

    test('dates en français', () {
      expect(Dates.jourMois(DateTime(2026, 10, 5)), '5 oct.');
      expect(Dates.complet(DateTime(2026, 9, 28)), 'lun. 28 sept.');
    });
  });

  testWidgets('admin sur ordinateur : 4 sections, charge et versement', (tester) async {
    final repo = await _afficher(tester, const Size(1280, 900));

    expect(find.text('120 000 FCFA'), findsOneWidget);
    expect(find.text('+20 %'), findsWidgets);
    expect(find.text('Fast-Food'), findsOneWidget);

    await tester.tap(find.text('Prévisions').first);
    await tester.pumpAndSettle();
    expect(find.text('Manque prévu : 33 000 FCFA'), findsOneWidget);
    expect(find.textContaining('Prévisions peu fiables'), findsOneWidget);

    await tester.tap(find.text('Charges').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nouvelle charge'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Libellé (ex. Loyer octobre, Salaire Awa)'), 'Salaire Awa');
    await tester.enterText(find.widgetWithText(TextField, 'Montant'), '75000');
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(repo.chargesCreees.single.libelle, 'Salaire Awa');
    expect(repo.chargesCreees.single.montant, 75000);
    expect(repo.chargesCreees.single.restaurantId, 'r1');

    await tester.tap(find.text('Épargne').first);
    await tester.pumpAndSettle();
    expect(find.text('24 000 FCFA'), findsOneWidget);
    await tester.tap(find.text('Enregistrer un versement'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(repo.versements.single, ('r1', 12000));
  });

  testWidgets('admin sur téléphone : aucune section ne déborde', (tester) async {
    await _afficher(tester, const Size(360, 740));
    expect(tester.takeException(), isNull, reason: 'Performance');
    for (final s in ['Charges', 'Pourboires', 'Stocks cuisine']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(s)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: s);
    }
    for (final s in ['Prévisions', 'Épargne']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Plus')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text(s)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: s);
    }
  });

  testWidgets('admin sur téléphone : 4 onglets en bas, le reste derrière « Plus »', (tester) async {
    await _afficher(tester, const Size(360, 740));
    final barre = find.byType(NavigationBar);
    expect(find.descendant(of: barre, matching: find.byType(NavigationDestination)), findsNWidgets(5));
    for (final s in ['Performance', 'Charges', 'Pourboires', 'Stocks cuisine', 'Plus']) {
      expect(find.descendant(of: barre, matching: find.text(s)), findsOneWidget, reason: s);
    }
    for (final s in ['Prévisions', 'Épargne', 'Charges fixes', 'Bénéfices & Marges', 'Archivage']) {
      expect(find.descendant(of: barre, matching: find.text(s)), findsNothing, reason: s);
    }

    await tester.tap(find.descendant(of: barre, matching: find.text('Plus')));
    await tester.pumpAndSettle();
    final feuille = find.byType(BottomSheet);
    for (final s in ['Prévisions', 'Épargne', 'Charges fixes', 'Bénéfices & Marges', 'Archivage']) {
      expect(find.descendant(of: feuille, matching: find.text(s)), findsOneWidget, reason: s);
    }

    await tester.tap(find.descendant(of: feuille, matching: find.text('Prévisions')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    // Le titre en haut donne le nom de la section ouverte depuis « Plus ».
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Prévisions')), findsOneWidget);
    expect(find.byType(VuePrevisions), findsOneWidget);
    expect(tester.widget<NavigationBar>(barre).selectedIndex, 4);

    await tester.tap(find.descendant(of: barre, matching: find.text('Charges')));
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(barre).selectedIndex, 1);
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Charges')), findsOneWidget);

    // En haut : établissements et interface manager passent dans le menu ⋮.
    expect(find.byTooltip('Gérer les établissements'), findsNothing);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('Établissements'), findsOneWidget);
    expect(find.text('Interface manager'), findsOneWidget);
  });

  testWidgets('admin : mêmes réglages de mise en place que le gérant, depuis « Plus » sur téléphone', (tester) async {
    final mep = _FausseMiseEnPlace();
    await _afficher(tester, const Size(360, 740), miseEnPlace: mep);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Plus')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Mise en place')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(VueMiseEnPlace), findsOneWidget);
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Mise en place')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('mep-part-moins')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mep-part-moins')));
    await tester.pump();
    expect(find.text('70 %'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('mep-enregistrer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mep-enregistrer')));
    await tester.pumpAndSettle();
    expect(mep.enregistre?.partPct, 70);
    expect(mep.restaurantEnregistre, isNull); // « Tous les établissements » : celui de l'admin
  });

  testWidgets('admin sur ordinateur : section « Mise en place » dans le menu de gauche', (tester) async {
    await _afficher(tester, const Size(1280, 900), miseEnPlace: _FausseMiseEnPlace());
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Mise en place')));
    await tester.pumpAndSettle();
    expect(find.text('Réglages'), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
  });
}

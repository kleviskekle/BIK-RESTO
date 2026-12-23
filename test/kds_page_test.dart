import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/di/providers.dart';
import 'package:resto_manager/core/notifications/alertes_sonores.dart';
import 'package:resto_manager/core/theme/app_theme.dart';
import 'package:resto_manager/features/auth/domain/entities/employe.dart';
import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/features/auth/domain/entities/role_employe.dart';
import 'package:resto_manager/features/auth/presentation/controllers/session_controller.dart';
import 'package:resto_manager/features/cuisine/domain/entities/commande_cuisine.dart';
import 'package:resto_manager/features/cuisine/domain/repositories/cuisine_repository.dart';
import 'package:resto_manager/features/cuisine/presentation/controllers/kds_providers.dart';
import 'package:resto_manager/features/cuisine/presentation/pages/kds_page.dart';
import 'package:resto_manager/features/mise_en_place/data/mise_en_place_repository.dart';
import 'package:resto_manager/features/mise_en_place/domain/mise_en_place.dart';
import 'package:resto_manager/features/mise_en_place/presentation/mise_en_place_providers.dart';
import 'package:resto_manager/features/cuisine/presentation/widgets/synthese_grill.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Session extends SessionController {
  _Session(this.role);

  final RoleEmploye role;

  @override
  Future<EtatSession> build() async => EmployeConnecte(
        Employe(id: 'e', nom: 'Employé', role: role, restaurantId: 'r'),
        const Restaurant(id: 'r', nom: 'Maquis Demo'),
      );
}

LigneCuisine _l(String id, String produit, int q, [StatutCuisine s = StatutCuisine.enAttente]) =>
    LigneCuisine(id: id, produit: produit, activiteId: 'g', activite: 'Brochettes', quantite: q, statut: s);

CommandeCuisine _c(String id, int numero, List<LigneCuisine> lignes) => CommandeCuisine(
      id: id,
      numero: numero,
      type: TypeCommande.emporter,
      numTable: null,
      statut: CommandeCuisine.statutCommandeDe(lignes),
      creeLe: DateTime.now().subtract(const Duration(minutes: 12)),
      serveuse: 'Seydou',
      lignes: lignes,
    );

final _commandesGrill = [
  _c('c1', 9, [_l('a', 'Saucisse', 6), _l('b', 'Pintade', 2)]),
  _c('c2', 10, [_l('c', 'Saucisse', 4, StatutCuisine.enPreparation), _l('d', 'Ailes de poulet', 8)]),
  _c('c3', 11, [_l('e', 'Pintade', 2), _l('f', 'Brochette de boeuf', 3, StatutCuisine.prete)]),
];

class _Repo implements CuisineRepository {
  _Repo(this.poste, this.commandes);

  final PosteCuisine? poste;
  final List<CommandeCuisine> commandes;

  @override
  Future<TableauCuisine> listerCommandes() async => TableauCuisine(posteImpose: poste, commandes: commandes);

  List<CommandeCuisine> historique = const [];

  @override
  Future<List<CommandeCuisine>> listerHistorique() async => historique;

  @override
  Future<List<Activite>> listerActivites() async => const [];

  final appels = <String>[];

  @override
  Future<void> changerStatutLignes(String commandeId, StatutCuisine statut, [List<String>? lignes]) async {
    appels.add('$commandeId:${statut.code}');
    if (statut != StatutCuisine.prete) {
      // Comme le serveur : les lignes visées changent de statut (ex. accusé de réception).
      final i = commandes.indexWhere((x) => x.id == commandeId);
      if (i < 0) return;
      final c = commandes[i];
      final nouvelles = [
        for (final l in c.lignes) (lignes == null || lignes.contains(l.id)) ? l.avecStatut(statut) : l,
      ];
      commandes[i] = CommandeCuisine(
        id: c.id,
        numero: c.numero,
        type: c.type,
        numTable: null,
        statut: CommandeCuisine.statutCommandeDe(nouvelles),
        creeLe: c.creeLe,
        serveuse: c.serveuse,
        emetteurRole: c.emetteurRole,
        lignes: nouvelles,
      );
      return;
    }
    {
      // Comme le serveur : terminée -> disparaît des commandes actives, entre dans l'historique.
      final c = commandes.firstWhere((x) => x.id == commandeId);
      commandes.removeWhere((x) => x.id == commandeId);
      historique = [
        CommandeCuisine(
          id: c.id,
          numero: c.numero,
          type: c.type,
          numTable: null,
          statut: StatutCommande.prete,
          creeLe: c.creeLe,
          serveuse: c.serveuse,
          lignes: [for (final l in c.lignes) l.avecStatut(StatutCuisine.prete)],
          termineLe: DateTime(2026, 9, 28, 12, 34),
        ),
      ];
    }
  }

  @override
  Future<void> marquerServie(String commandeId) async {}

  @override
  Stream<EvenementTempsReel> suivreChangements(String restaurantId) => const Stream.empty();

  @override
  Set<String> postesAppareil() => const {};

  @override
  Future<void> definirPostesAppareil(Set<String> activites) async {}
}

/// Alertes factices : mémorise l'alerte continue en cours.
class _Sons implements AlertesSonores {
  final enBoucle = <Object>{};
  int demarrages = 0;
  final sonsJoues = <SonAlerte>[];
  @override
  Future<void> bip() async {}
  @override
  Future<void> sonnerie() async {}
  @override
  Future<void> vibrer() async {}
  @override
  Future<void> demarrerAlerteContinue(Object source, SonAlerte son) async {
    if (enBoucle.isEmpty) {
      demarrages++;
      sonsJoues.add(son);
    }
    enBoucle.add(source);
  }

  @override
  Future<void> arreterAlerte(Object source) async => enBoucle.remove(source);

  @override
  void notifier({required String titre, String? corps}) {}

  @override
  Future<void> demanderPermissionNotifications() async {}
}

/// Mise en place factice : un lot de 4 shawarmas à lancer.
class _Mep implements MiseEnPlaceRepository {
  _Mep(this.courant);
  EtatMiseEnPlace courant;
  int lances = 0;

  @override
  Future<EtatMiseEnPlace> etat({String? restaurantId}) async => courant;

  @override
  Future<EtatMiseEnPlace> lancer(String preparationId, int quantite, {String? restaurantId}) async {
    lances++;
    return courant = EtatMiseEnPlace.depuisJson({'preparations': [_prepMep('en_cours', restants: quantite)]});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _prepMep(String raison, {int restants = 0}) => {
      'id': 'p1',
      'nom': 'Shawarma',
      'produits': ['SHAWARMA'],
      'lot': restants == 0
          ? null
          : {'id': 'l1', 'quantite': restants, 'report': 0, 'retires': 0, 'vendus': 0, 'restants': restants, 'age_min': 0},
      'restants': restants,
      'a_retirer': 0,
      'proposition': raison == 'a_lancer' ? {'quantite': 4, 'cible': 4} : null,
      'raison': raison,
      'prevision': {'attendus': 4, 'habituel': 4, 'rythme': 1},
    };

Future<void> _afficher(WidgetTester tester, Size taille, RoleEmploye role, _Repo repo, [_Sons? sons, _Mep? mep]) async {
  tester.view.physicalSize = taille;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sessionControllerProvider.overrideWith(() => _Session(role)),
      cuisineRepositoryProvider.overrideWithValue(repo),
      alertesSonoresProvider.overrideWithValue(sons ?? _Sons()),
      sharedPreferencesProvider.overrideWithValue(preferences),
      if (mep != null) miseEnPlaceRepositoryProvider.overrideWithValue(mep),
    ],
    child: MaterialApp(theme: AppTheme.clair(), home: const KdsPage()),
  ));
  await tester.pumpAndSettle();
}

Color _fondEcran(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).first)).scaffoldBackgroundColor;

void main() {
  test('pièces à cuire : regroupées par article, hors lignes prêtes, triées', () {
    final p = PiecesACuire.depuis(_commandesGrill);
    expect(p.map((x) => (x.produit, x.quantite, x.enCuisson)), [
      ('Saucisse', 10, 4),
      ('Ailes de poulet', 8, 0),
      ('Pintade', 4, 0),
    ]);
  });

  testWidgets('brochettier : ambiance grill + synthèse des pièces à cuire', (tester) async {
    // Commandes déjà acceptées (sinon l'accusé de réception bloque l'écran).
    const enCours = StatutCuisine.enPreparation;
    final acceptees = [
      _c('c1', 9, [_l('a', 'Saucisse', 6, enCours), _l('b', 'Pintade', 2, enCours)]),
      _c('c2', 10, [_l('c', 'Saucisse', 4, enCours), _l('d', 'Ailes de poulet', 8, enCours)]),
      _c('c3', 11, [_l('e', 'Pintade', 2, enCours), _l('f', 'Brochette de boeuf', 3, StatutCuisine.prete)]),
    ];
    await _afficher(tester, const Size(1280, 800), RoleEmploye.brochettier, _Repo(PosteCuisine.grill, acceptees));

    expect(_fondEcran(tester), const Color(0xFF1C1B1A)); // anthracite
    expect(find.text('Brochettes'), findsWidgets); // titre du poste
    final synthese = find.byType(SyntheseGrill);
    expect(find.descendant(of: synthese, matching: find.text('À cuire : 22 pièces')), findsOneWidget);
    expect(find.descendant(of: synthese, matching: find.text('10')), findsOneWidget);
    expect(find.descendant(of: synthese, matching: find.text('Saucisse')), findsOneWidget);
    expect(find.descendant(of: synthese, matching: find.text('dont 10 sur le feu')), findsOneWidget);
    expect(find.text('Vente Brochettes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cuisine : fond #121212, chrono « à surveiller » après 12 min, sans synthèse', (tester) async {
    final commandes = [
      _c('k1', 3, [
        const LigneCuisine(
            id: 'x',
            produit: 'Burger classique',
            activiteId: 'ff',
            activite: 'Fast-Food',
            quantite: 2,
            statut: StatutCuisine.enPreparation), // déjà acceptée
      ]),
    ];
    await _afficher(
        tester, const Size(1280, 800), RoleEmploye.cuisine, _Repo(PosteCuisine.cuisine, commandes));

    expect(_fondEcran(tester), const Color(0xFF121212));
    expect(find.byType(SyntheseGrill), findsNothing);
    expect(find.text('N°3'), findsOneWidget);
    expect(find.text('12 min'), findsOneWidget);
    expect(find.text('à surveiller'), findsOneWidget);
    expect(commandes.single.statut, StatutCommande.enCuisine);
    expect(tester.takeException(), isNull);
  });

  testWidgets('« Prête » : la commande quitte l’écran de travail pour l’historique, en lecture seule',
      (tester) async {
    final repo = _Repo(PosteCuisine.cuisine, [
      _c('k1', 7, [
        const LigneCuisine(
            id: 'x',
            produit: 'Burger classique',
            activiteId: 'ff',
            activite: 'Fast-Food',
            quantite: 2,
            statut: StatutCuisine.enPreparation),
      ]),
    ]);
    await _afficher(tester, const Size(1280, 800), RoleEmploye.cuisine, repo);

    expect(find.text('En cours (1)'), findsOneWidget);
    expect(find.text('Historique (0)'), findsOneWidget);
    expect(find.text('Prêtes'), findsNothing); // plus de colonne « Prêtes » sur l'écran de travail

    await tester.tap(find.widgetWithText(FilledButton, 'Prête'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(repo.appels, ['k1:prete']);
    expect(find.text('N°7'), findsNothing); // a quitté l'écran de travail
    expect(find.text('En cours (0)'), findsOneWidget);
    expect(find.text('Historique (1)'), findsOneWidget);

    await tester.tap(find.text('Historique (1)'));
    await tester.pumpAndSettle();
    expect(find.text('N°7'), findsOneWidget);
    expect(find.text('Terminée à 12:34'), findsOneWidget);
    expect(find.text('En attente de récupération'), findsOneWidget);
    expect(find.text('Burger classique'), findsOneWidget);
    // Lecture seule : aucun bouton d'action, un tap ne change rien
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    await tester.tap(find.text('Burger classique'));
    await tester.pumpAndSettle();
    expect(repo.appels, ['k1:prete']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accusé de réception : plein écran bloquant jusqu’à « Accepter la commande »', (tester) async {
    final repo = _Repo(PosteCuisine.cuisine, [
      CommandeCuisine(
        id: 'n1',
        numero: 31,
        type: TypeCommande.surPlace,
        numTable: null,
        statut: StatutCommande.enAttente,
        creeLe: DateTime(2026, 9, 28, 12, 5),
        serveuse: 'Fatou Manager',
        emetteurRole: 'manager',
        lignes: const [
          LigneCuisine(
              id: 'l1',
              produit: 'Chawarma poulet',
              activiteId: 'ff',
              activite: 'Fast-Food',
              quantite: 3,
              statut: StatutCuisine.enAttente),
        ],
      ),
    ]);
    final sons = _Sons();
    await _afficher(tester, const Size(1280, 800), RoleEmploye.cuisine, repo, sons);

    // Sonnerie + vibration en boucle dès l'arrivée
    expect(sons.enBoucle, isNotEmpty);
    expect(sons.demarrages, 1);
    expect(sons.sonsJoues, [SonAlerte.clocheCuisine]); // cloche de cuisine

    // Écran bloqué : détails de la commande et émetteur
    expect(find.text('Nouvelle commande'), findsOneWidget);
    expect(find.text('N°31'), findsOneWidget);
    expect(find.text('Émise par Fatou Manager (Manager)'), findsOneWidget);
    expect(find.text('3×'), findsOneWidget);
    expect(find.text('Chawarma poulet'), findsOneWidget);
    expect(find.text('En cours (0)'), findsNothing); // onglets de travail inaccessibles

    await tester.tap(find.text('Accepter la commande'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(repo.appels, ['n1:en_preparation']);
    expect(sons.enBoucle, isEmpty); // alerte coupée par « Accepter »
    expect(sons.demarrages, 1);
    expect(find.text('Nouvelle commande'), findsNothing); // écran libéré
    expect(find.text('En cours (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('file d’acceptation : « 1 sur 3 », suivante aussitôt, alerte continue puis écran libéré',
      (tester) async {
    CommandeCuisine nouvelle(String id, int numero, int minutes) => CommandeCuisine(
          id: id,
          numero: numero,
          type: TypeCommande.emporter,
          numTable: null,
          statut: StatutCommande.enAttente,
          creeLe: DateTime(2026, 9, 28, 12, minutes),
          serveuse: 'Awa',
          emetteurRole: 'serveuse',
          lignes: [
            LigneCuisine(
                id: 'l$id',
                produit: 'Burger',
                activiteId: 'ff',
                activite: 'Fast-Food',
                quantite: 1,
                statut: StatutCuisine.enAttente),
          ],
        );
    final repo = _Repo(PosteCuisine.cuisine, [nouvelle('a', 41, 3), nouvelle('b', 42, 1), nouvelle('c', 43, 2)]);
    final sons = _Sons();
    await _afficher(tester, const Size(1280, 800), RoleEmploye.cuisine, repo, sons);

    // La plus ancienne d'abord : 42 (12:01), 43 (12:02), 41 (12:03)
    for (final (rang, numero, restantes) in [(1, 42, 3), (2, 43, 2), (3, 41, 1)]) {
      expect(find.text('Commande $rang sur 3'), findsOneWidget);
      expect(find.text('$restantes à accepter'), findsOneWidget);
      expect(find.text('N°$numero'), findsOneWidget);
      expect(sons.enBoucle, isNotEmpty);
      await tester.tap(find.text('Accepter la commande'));
      await tester.pump(); // suivante affichée immédiatement
      await tester.pumpAndSettle();
    }

    expect(repo.appels, ['b:en_preparation', 'c:en_preparation', 'a:en_preparation']);
    expect(sons.demarrages, 1); // boucle ininterrompue entre les commandes
    expect(sons.enBoucle, isEmpty); // coupée après la dernière
    expect(find.text('Nouvelle commande'), findsNothing); // écran de travail retrouvé
    expect(find.text('En cours (3)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('manager : supervision en lecture seule, prix des articles et totaux', (tester) async {
    CommandeCuisine commande(String id, int numero, List<LigneCuisine> lignes, int total) => CommandeCuisine(
          id: id,
          numero: numero,
          type: TypeCommande.surPlace,
          numTable: null,
          statut: CommandeCuisine.statutCommandeDe(lignes),
          creeLe: DateTime.now().subtract(const Duration(minutes: 4)),
          serveuse: 'Awa',
          lignes: lignes,
          total: total,
        );
    final repo = _Repo(null, [
      commande('m1', 51, [
        const LigneCuisine(
            id: 'a',
            produit: 'Bière 65 cl',
            activiteId: 'bar',
            activite: 'Bar',
            quantite: 1,
            statut: StatutCuisine.enAttente,
            prixUnitaire: 1000),
        const LigneCuisine(
            id: 'b',
            produit: 'Burger',
            activiteId: 'ff',
            activite: 'Fast-Food',
            quantite: 2,
            statut: StatutCuisine.enAttente,
            prixUnitaire: 2500),
      ], 6000),
      commande('m2', 52, [
        const LigneCuisine(
            id: 'c',
            produit: 'Frites',
            activiteId: 'ff',
            activite: 'Fast-Food',
            quantite: 1,
            statut: StatutCuisine.enPreparation,
            prixUnitaire: 1000),
      ], 1000),
    ]);
    await _afficher(tester, const Size(1280, 900), RoleEmploye.manager, repo);

    // Pas d'accusé de réception bloquant ni d'action
    expect(find.text('Accepter la commande'), findsNothing);
    expect(find.text('Démarrer la cuisson'), findsNothing);
    expect(find.text('Prête'), findsNothing);
    expect(find.byTooltip('Plus'), findsNothing);

    // Prix par article, total encadré, synthèse en tête
    expect(find.text('1 000 FCFA'), findsWidgets);
    expect(find.text('5 000 FCFA'), findsOneWidget); // 2 × 2 500
    expect(find.text('2 500 FCFA / u.'), findsOneWidget);
    expect(find.byKey(const ValueKey('total-commande-cuisine')), findsNWidgets(2));
    expect(find.text('6 000 FCFA'), findsOneWidget);
    expect(find.text('Total en cuisine : 7 000 FCFA (2 commandes)', findRichText: true), findsOneWidget);

    // Toucher un article ne change rien
    await tester.tap(find.text('Burger'));
    await tester.pumpAndSettle();
    expect(repo.appels, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accusé de réception fermé autrement (déconnexion...) : alerte coupée, pas de son fantôme',
      (tester) async {
    final sons = _Sons();
    await _afficher(
        tester, const Size(1280, 800), RoleEmploye.brochettier, _Repo(PosteCuisine.grill, _commandesGrill), sons);
    expect(find.text('Accepter la commande'), findsOneWidget);
    expect(sons.enBoucle, isNotEmpty);

    await tester.pumpWidget(const SizedBox()); // écran retiré sans acceptation
    expect(sons.enBoucle, isEmpty);
  });

  testWidgets('grill sur téléphone : pas de débordement', (tester) async {
    await _afficher(
        tester, const Size(360, 740), RoleEmploye.brochettier, _Repo(PosteCuisine.grill, _commandesGrill));
    expect(tester.takeException(), isNull);
  });

  testWidgets('mise en place : une nouvelle commande passe devant, puis le plein écran shawarma revient', (tester) async {
    final repo = _Repo(PosteCuisine.cuisine, []);
    final sons = _Sons();
    final mep = _Mep(EtatMiseEnPlace.depuisJson({'preparations': [_prepMep('a_lancer')]}));
    await _afficher(tester, const Size(1280, 800), RoleEmploye.cuisine, repo, sons, mep);
    expect(find.text('DÉMARREZ'), findsOneWidget);

    // Une commande arrive pendant que le lot attend : l'accusé de réception passe devant.
    repo.commandes.add(_c('n9', 40, [_l('z', 'Shawarma', 1)]));
    final conteneur = ProviderScope.containerOf(tester.element(find.byType(KdsPage)));
    await conteneur.read(kdsProvider.notifier).rafraichir();
    await tester.pumpAndSettle();
    expect(find.text('Nouvelle commande'), findsOneWidget);
    expect(find.text('DÉMARREZ'), findsNothing);

    // Commande acceptée : le plein écran shawarma revient, car le lot n'est ni lancé ni reporté.
    await tester.tap(find.text('Accepter la commande'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Nouvelle commande'), findsNothing);
    expect(find.text('DÉMARREZ'), findsOneWidget);
    expect(sons.enBoucle, isNotEmpty); // il sonne de nouveau

    // « C'est parti » : l'écran se ferme et laisse les commandes.
    await tester.tap(find.byKey(const ValueKey('mep-confirmer')));
    await tester.pumpAndSettle();
    expect(mep.lances, 1);
    expect(find.text('DÉMARREZ'), findsNothing);
    expect(find.text('En cours (1)'), findsOneWidget);
  });
}

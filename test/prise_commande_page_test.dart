import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/di/providers.dart';
import 'package:resto_manager/core/theme/app_theme.dart';
import 'package:resto_manager/features/auth/domain/entities/employe.dart';
import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/features/auth/domain/entities/role_employe.dart';
import 'package:resto_manager/features/auth/presentation/controllers/session_controller.dart';
import 'package:resto_manager/features/serveuse/domain/entities/commande.dart';
import 'package:resto_manager/features/serveuse/domain/entities/panier.dart';
import 'package:resto_manager/features/serveuse/domain/entities/menu_du_moment.dart';
import 'package:resto_manager/features/serveuse/domain/entities/produit.dart';
import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';
import 'package:resto_manager/features/serveuse/domain/entities/suggestion.dart';
import 'package:resto_manager/features/serveuse/domain/entities/wallet.dart';
import 'package:resto_manager/features/serveuse/domain/repositories/commande_repository.dart';
import 'package:resto_manager/features/serveuse/domain/repositories/suggestion_repository.dart';
import 'package:resto_manager/features/serveuse/presentation/pages/prise_commande_page.dart';
import 'package:resto_manager/features/serveuse/domain/entities/pourboire.dart';
import 'package:resto_manager/features/serveuse/presentation/controllers/pourboire_providers.dart';
import 'package:resto_manager/features/serveuse/presentation/widgets/detail_panier_sheet.dart';
import 'package:resto_manager/features/serveuse/presentation/widgets/tuile_produit.dart';
import 'package:resto_manager/features/serveuse/presentation/widgets/validation_commande_sheet.dart';
import 'package:resto_manager/features/defis/domain/defi.dart';
import 'package:resto_manager/features/defis/presentation/defis_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

late SharedPreferences _preferences;

class _FauxDefis extends MesDefisController {
  _FauxDefis(this.donnees);
  final MesDefis donnees;
  final collectes = <String>[];

  @override
  Future<MesDefis> build() async => donnees;

  @override
  Future<void> rafraichir() async {}

  @override
  Future<void> collecter(String defiId) async => collectes.add(defiId);
}

class _FausseSession extends SessionController {
  @override
  Future<EtatSession> build() async => const EmployeConnecte(
        Employe(id: 'e1', nom: 'Awa Serveuse', role: RoleEmploye.serveuse, restaurantId: 'r1'),
        Restaurant(id: 'r1', nom: 'Maquis Demo'),
      );
}

class _SessionBrochettier extends SessionController {
  @override
  Future<EtatSession> build() async => const EmployeConnecte(
        Employe(id: 'e2', nom: 'Seydou Brochettier', role: RoleEmploye.brochettier, restaurantId: 'r1'),
        Restaurant(id: 'r1', nom: 'Maquis Demo'),
      );
}

class _FauxRepo implements CommandeRepository {
  final envoyes = <Panier>[];
  final modes = <ModePaiement?>[];
  final encaissees = <String, ModePaiement>{};
  final _tempsReel = StreamController<EvenementTempsReel>.broadcast();

  /// Simule l'encaissement par le manager, reçu en temps réel.
  void encaisserParManager(String id, ModePaiement mode) {
    encaissees[id] = mode;
    _tempsReel.add(EvenementTempsReel.changement);
  }

  @override
  Stream<EvenementTempsReel> suivreMesCommandes(String restaurantId) => _tempsReel.stream;

  @override
  Future<void> confirmerRecuperation(String commandeId, ModePaiement mode) async {}

  @override
  Future<void> encaisserCommande(String commandeId, ModePaiement mode) async {
    encaissees[commandeId] = mode;
    _tempsReel.add(EvenementTempsReel.changement);
  }

  Future<CommandeCreee> venteDirecteExpress(Panier panier, ModePaiement mode) async =>
      const CommandeCreee(id: 'x', numero: 1, total: 0);

  @override
  Future<List<Produit>> listerProduits() async => const [
        Produit(id: 'b', nom: 'Burger classique', prix: 2500, activiteId: 'ff', activiteNom: 'Fast-Food'),
        Produit(id: 'f', nom: 'Frites', prix: 1000, activiteId: 'ff', activiteNom: 'Fast-Food'),
        Produit(
          id: 'c',
          nom: 'Coca-Cola 33 cl',
          prix: 500,
          activiteId: 'bar',
          activiteNom: 'Bar',
          suiviStock: true,
          stock: 48,
          // Lien cassé : la tuile doit afficher la vignette par défaut, sans erreur
          imageUrl: 'https://exemple.invalid/coca.png',
          sansPreparation: true, // Bar : vente directe au comptoir
        ),
      ];

  /// Statut simulé par commande (cuisine, récupération...).
  final statuts = <String, StatutCommande>{};

  void changerStatut(String id, StatutCommande s) {
    statuts[id] = s;
    _tempsReel.add(EvenementTempsReel.changement);
  }

  @override
  Future<CommandeCreee> envoyerCommande(Panier panier, {ModePaiement? modePaiement}) async {
    envoyes.add(panier);
    modes.add(modePaiement);
    return CommandeCreee(id: panier.idCommande, numero: 7, total: panier.total);
  }

  @override
  Future<List<CommandeResume>> mesCommandesDuJour({int heures = 48}) async => [
        for (final p in envoyes)
          CommandeResume(
            id: p.idCommande,
            numero: 7,
            type: p.type,
            numTable: null,
            statut: statuts[p.idCommande] ?? StatutCommande.enAttente,
            total: p.total,
            nbArticles: p.nbArticles,
            creeLe: DateTime(2026, 9, 27, 12, 30),
            encaissee: encaissees.containsKey(p.idCommande),
            modePaiement: encaissees[p.idCommande],
            lignes: [for (final l in p.lignes) (l.quantite, l.produit.nom)],
          ),
      ];

  @override
  Future<void> demanderRemiseCaisse(String commandeId, int montant) async {}
}

class _FauxSuggestionRepo implements SuggestionRepository {
  @override
  Future<ResultatMoteurSuggestion> suggererProduit(List<String> produitIds, {String? commandeId}) async =>
      ResultatMoteurSuggestion.aucune;
  @override
  Future<void> enregistrerSuggestions({
    required String commandeId,
    required List<SuggestionAcceptee> acceptees,
  }) async {}
  @override
  Future<void> crediterCommissions(String commandeId) async {}
  @override
  Future<List<MenuDuMoment>> menusDuMoment() async => const [];
  @override
  Future<WalletSolde> monWallet() async =>
      const WalletSolde(solde: 0, transactions: []);
  @override
  Future<void> enregistrerEvenement({
    required String type,
    required String produitId,
    String? regleId,
    String? declencheurId,
    String? commandeId,
    bool estCombo = false,
  }) async {}
}

/// Moteur Menu Top simulé : propose des Frites dès qu'un Burger est au panier.
class _SuggestionFrites extends _FauxSuggestionRepo {
  final appels = <List<String>>[];

  @override
  Future<ResultatMoteurSuggestion> suggererProduit(List<String> produitIds, {String? commandeId}) async {
    appels.add(List.of(produitIds));
    if (!produitIds.contains('b')) return ResultatMoteurSuggestion.aucune;
    return const ResultatMoteurSuggestion(
      suggestion: SuggestionProduit(
        produitId: 'f',
        nom: 'Frites',
        prix: 1000,
        activiteId: 'ff',
        activiteNom: 'Fast-Food',
        raisonLabel: 'Souvent commandé ensemble',
        source: SuggestionSource.intelligent,
        famille: FamilleArticle.accompagnement,
        declencheurId: 'b',
      ),
    );
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    _preferences = await SharedPreferences.getInstance();
  });

  testWidgets('brochettier : vente directe encaissée (mode de paiement), sans envoi en cuisine', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FauxRepo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_SessionBrochettier.new),
        commandeRepositoryProvider.overrideWithValue(repo),
        suggestionRepositoryProvider.overrideWithValue(_FauxSuggestionRepo()),
        sharedPreferencesProvider.overrideWithValue(_preferences),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Burger classique'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choix-emporter')));
    await tester.pumpAndSettle();

    // Résumé : paiement reçu + « Encaisser la vente » (pas « Envoyer en cuisine »)
    expect(find.text('Paiement reçu'), findsOneWidget);
    expect(find.text('Envoyer en cuisine'), findsNothing);
    await tester.tap(find.text('Mobile Money'));
    await tester.pump();
    await tester.ensureVisible(find.text('Encaisser la vente'));
    await tester.tap(find.text('Encaisser la vente'));
    await tester.pumpAndSettle();

    expect(repo.envoyes, hasLength(1));
    expect(repo.modes, [ModePaiement.mobileMoney]);
    expect(find.textContaining('Vente n°7 encaissée'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('serveuse : boissons seules = vente directe au comptoir ; panier mixte = cuisine', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FauxRepo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_FausseSession.new),
        commandeRepositoryProvider.overrideWithValue(repo),
        suggestionRepositoryProvider.overrideWithValue(_FauxSuggestionRepo()),
        sharedPreferencesProvider.overrideWithValue(_preferences),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();

    Future<void> valider(String type) async {
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('choix-$type')));
      await tester.pumpAndSettle();
    }

    // 1) Uniquement un Coca (Bar) : vente directe encaissée
    await tester.tap(find.text('Coca-Cola 33 cl'));
    await tester.pumpAndSettle();
    await valider('surPlace');
    expect(find.text('Paiement reçu'), findsOneWidget);
    await tester.ensureVisible(find.text('Encaisser la vente'));
    await tester.tap(find.text('Encaisser la vente'));
    await tester.pumpAndSettle();
    expect(repo.modes, [ModePaiement.espece]);
    expect(find.textContaining('Vente n°7 encaissée'), findsOneWidget);

    // 2) Burger + Coca : envoi en cuisine, sans encaissement immédiat
    await tester.pump(const Duration(seconds: 5)); // le message de confirmation se retire
    await tester.pumpAndSettle();
    await tester.tap(find.text('Burger classique'));
    await tester.tap(find.text('Coca-Cola 33 cl'));
    await tester.pumpAndSettle();
    await valider('surPlace');
    expect(find.text('Paiement reçu'), findsNothing);
    await tester.ensureVisible(find.text('Envoyer en cuisine'));
    await tester.tap(find.text('Envoyer en cuisine'));
    await tester.pumpAndSettle();
    expect(repo.modes, [ModePaiement.espece, null]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('serveuse : encaisse elle-même une commande depuis « Mes commandes »', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FauxRepo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_FausseSession.new),
        commandeRepositoryProvider.overrideWithValue(repo),
        suggestionRepositoryProvider.overrideWithValue(_FauxSuggestionRepo()),
        sharedPreferencesProvider.overrideWithValue(_preferences),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Burger classique'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choix-surPlace')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Envoyer en cuisine'));
    await tester.tap(find.text('Envoyer en cuisine'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Mes commandes'));
    await tester.pumpAndSettle();
    final id = repo.envoyes.single.idCommande;
    // Sur place en cuisine : pas encore dû, pas de bouton
    expect(find.byKey(ValueKey('encaisser-$id')), findsNothing);
    expect(find.text('Paiement à table'), findsOneWidget);

    // Récupérée et servie à table : « À encaisser » + « Récupérer l'argent 💰 »
    repo.changerStatut(id, StatutCommande.recuperee);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('À encaisser 2 500 FCFA'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('encaisser-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('encaisser-mes-mobile_money')));
    await tester.pumpAndSettle();
    expect(repo.encaissees[id], ModePaiement.mobileMoney);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('encaisser-$id')), findsNothing); // encaissée : plus de bouton
    expect(tester.takeException(), isNull);
  });

  test('panier : vente directe seulement si aucun article n’est à préparer', () {
    const coca = Produit(id: 'c', nom: 'Coca', prix: 500, activiteId: 'bar', activiteNom: 'Bar', sansPreparation: true);
    const burger = Produit(id: 'b', nom: 'Burger', prix: 2500, activiteId: 'ff', activiteNom: 'Fast-Food');
    const vide = Panier(idCommande: 'x');
    expect(vide.venteDirecte, isFalse);
    expect(vide.ajouter(coca).venteDirecte, isTrue);
    expect(vide.ajouter(coca).ajouter(burger).venteDirecte, isFalse);
  });

  testWidgets('serveuse : pas de choix de paiement, envoi en cuisine (cycle normal)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FauxRepo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_FausseSession.new),
        commandeRepositoryProvider.overrideWithValue(repo),
        suggestionRepositoryProvider.overrideWithValue(_FauxSuggestionRepo()),
        sharedPreferencesProvider.overrideWithValue(_preferences),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Burger classique'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choix-surPlace')));
    await tester.pumpAndSettle();
    expect(find.text('Paiement reçu'), findsNothing);
    await tester.ensureVisible(find.text('Envoyer en cuisine'));
    await tester.tap(find.text('Envoyer en cuisine'));
    await tester.pumpAndSettle();
    expect(repo.modes, [null]);
  });

  test('colonnes de la carte : 2 sur téléphone, 3 puis 4 sur tablette', () {
    expect(colonnesCarte(320), 2);
    expect(colonnesCarte(412), 2);
    expect(colonnesCarte(600), 3);
    expect(colonnesCarte(900), 4);
  });

  testWidgets('tuiles sans débordement sur téléphone, grande police et panier rempli', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_FausseSession.new),
        commandeRepositoryProvider.overrideWithValue(_FauxRepo()),
        suggestionRepositoryProvider.overrideWithValue(_FauxSuggestionRepo()),
        sharedPreferencesProvider.overrideWithValue(_preferences),
      ],
      child: MaterialApp(
        theme: AppTheme.clair(),
        builder: (context, enfant) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: enfant!,
        ),
        home: const PriseCommandePage(),
      ),
    ));
    await tester.pumpAndSettle();
    for (final nom in ['Burger classique', 'Coca-Cola 33 cl']) {
      await tester.tap(find.text(nom));
      await tester.pumpAndSettle();
    }
    expect(find.byTooltip('Ajouter un'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('prise de commande complète sur un écran de téléphone', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FauxRepo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_FausseSession.new),
        commandeRepositoryProvider.overrideWithValue(repo),
        suggestionRepositoryProvider.overrideWithValue(_FauxSuggestionRepo()),
        sharedPreferencesProvider.overrideWithValue(_preferences),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();

    // En-tête : nom de l'établissement
    expect(find.text('Maquis Demo'), findsOneWidget);
    expect(find.text('Nouvelle commande'), findsNothing);

    // Profil et à propos : employé + « BIK Resto — Business Intelligence By Klevis »
    await tester.tap(find.byTooltip('Profil et à propos'));
    await tester.pumpAndSettle();
    expect(find.text('Awa Serveuse'), findsOneWidget);
    expect(find.text('Service · Maquis Demo'), findsOneWidget);
    expect(find.textContaining('BIK Resto — Business Intelligence By Klevis'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(10, 10)); // ferme le panneau
    await tester.pumpAndSettle();

    // Carte et filtres
    expect(find.text('Burger classique'), findsOneWidget);
    expect(find.text('48 en stock'), findsOneWidget); // stock discret (point coloré)
    expect(find.widgetWithText(ChoiceChip, 'Bar'), findsOneWidget);
    // Plus de badge de catégorie dans les cartes : « Bar » n'apparaît que dans les filtres
    expect(find.descendant(of: find.byType(TuileProduit), matching: find.text('Bar')), findsNothing);

    // Photo seulement si l'article en a une (lien cassé -> vignette par défaut, sans erreur)
    expect(find.byKey(const ValueKey('vignette-par-defaut')), findsOneWidget);

    // Grille : 2 colonnes sur téléphone, cartes entières dans l'écran
    final tuiles = find.byType(TuileProduit);
    final premiere = tester.getRect(tuiles.at(0));
    expect(tester.getRect(tuiles.at(1)).top, premiere.top); // même rangée
    expect(tester.getRect(tuiles.at(2)).top, greaterThan(premiere.top)); // rangée suivante
    expect(premiere.width, greaterThan(150));
    expect(find.text('Brochettes'), findsNothing); // (pas de brochettes dans ce jeu d'essai)

    // Recherche instantanée (sans accents ni majuscules)
    final recherche = find.widgetWithText(TextField, 'Rechercher un article…');
    await tester.enterText(recherche, 'COCA');
    await tester.pump();
    expect(find.text('Coca-Cola 33 cl'), findsOneWidget);
    expect(find.text('Burger classique'), findsNothing);
    await tester.enterText(recherche, 'pizza');
    await tester.pump();
    expect(find.text('Aucun article ne correspond à « pizza ».'), findsOneWidget);
    await tester.tap(find.byTooltip('Effacer la recherche'));
    await tester.pump();
    expect(find.text('Burger classique'), findsOneWidget);
    expect(tester.takeException(), isNull);

    Finder surTuile(String produit, String tooltip) => find.descendant(
          of: find.ancestor(of: find.text(produit), matching: find.byType(TuileProduit)),
          matching: find.byTooltip(tooltip),
        );

    // Plus de choix Sur place / À emporter ni de table en haut de l'écran
    expect(find.text('Sur place'), findsNothing);
    expect(find.widgetWithText(TextField, 'Table'), findsNothing); // seule la recherche reste

    // 1 burger (tap sur la tuile), puis + sur la tuile, puis 1 coca
    await tester.tap(find.text('Burger classique'));
    await tester.pump();
    expect(surTuile('Burger classique', 'Ajouter un'), findsOneWidget); // boutons apparus
    await tester.tap(surTuile('Burger classique', 'Ajouter un'));
    await tester.tap(find.text('Coca-Cola 33 cl'));
    await tester.pump();
    expect(find.text('3 articles · Voir le détail'), findsOneWidget);
    expect(find.text('5 500 FCFA'), findsOneWidget);

    // − sur la tuile : 2 burgers -> 1 ; à 1 le bouton devient « Retirer du panier »
    await tester.tap(surTuile('Burger classique', 'Retirer un'));
    await tester.pump();
    expect(find.text('2 articles · Voir le détail'), findsOneWidget);
    await tester.tap(surTuile('Burger classique', 'Retirer du panier'));
    await tester.pump();
    expect(surTuile('Burger classique', 'Ajouter un'), findsNothing); // sorti du panier
    expect(find.text('1 article · Voir le détail'), findsOneWidget);

    // On remet 2 burgers
    await tester.tap(find.text('Burger classique'));
    await tester.tap(find.text('Burger classique'));
    await tester.pump();

    // Filtre Bar : le burger disparaît
    await tester.tap(find.widgetWithText(ChoiceChip, 'Bar'));
    await tester.pump();
    expect(find.text('Burger classique'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Tout'));
    await tester.pump();

    // Détail : ajuster, supprimer un article
    await tester.tap(find.text('3 articles · Voir le détail'));
    await tester.pumpAndSettle();
    expect(find.text('Détail de la commande'), findsOneWidget);
    final feuille = find.byType(DetailPanierSheet);
    final ligneCoca = find
        .ancestor(
            of: find.descendant(of: feuille, matching: find.text('Coca-Cola 33 cl')),
            matching: find.byType(Row))
        .first;
    await tester.tap(find.descendant(of: ligneCoca, matching: find.byTooltip('Supprimer l’article')));
    await tester.pump();
    expect(find.descendant(of: feuille, matching: find.text('Coca-Cola 33 cl')), findsNothing);
    await tester.tap(find.descendant(of: feuille, matching: find.byTooltip('Ajouter un')));
    await tester.pump();
    expect(find.descendant(of: feuille, matching: find.text('3')), findsOneWidget);
    await tester.tapAt(const Offset(180, 20)); // fermer la feuille
    await tester.pumpAndSettle();
    expect(find.text('3 articles · Voir le détail'), findsOneWidget);

    // Compteur avant envoi
    expect(find.text('Mes ventes du jour'), findsOneWidget);
    expect(find.text('Encaissé 0 FCFA'), findsOneWidget);

    // Étape 2 : « Valider » ouvre d'abord le choix du type, sans résumé ni envoi
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(find.text('Type de service'), findsOneWidget);
    expect(find.text('Sélectionnez le mode de service'), findsOneWidget);
    expect(find.byKey(const ValueKey('choix-surPlace')), findsOneWidget);
    expect(find.text('Service à table'), findsOneWidget);
    expect(find.byKey(const ValueKey('choix-emporter')), findsOneWidget);
    expect(find.text('Emballage rapide'), findsOneWidget);
    expect(find.text('Total à payer'), findsNothing);
    expect(find.text('Envoyer en cuisine'), findsNothing);
    expect(tester.takeException(), isNull);
    // Croix ✕ : retour au panier, rien n'est envoyé
    await tester.tap(find.byTooltip('Fermer'));
    await tester.pumpAndSettle();
    expect(find.text('Type de service'), findsNothing);
    expect(find.byType(ValidationCommandeSheet), findsNothing);

    // Étape 3 : « À emporter » -> résumé avec le type rappelé en haut
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choix-emporter')));
    await tester.pumpAndSettle();
    expect(find.text('Type de service'), findsNothing);
    final validation = find.byType(ValidationCommandeSheet);
    expect(find.text('Résumé de la commande'), findsOneWidget);
    expect(find.descendant(of: validation, matching: find.text('🛍️  À emporter')), findsOneWidget);
    // Récapitulatif : 3 burgers, total à payer
    expect(find.descendant(of: validation, matching: find.text('3×')), findsOneWidget);
    expect(find.descendant(of: validation, matching: find.text('Burger classique')), findsOneWidget);
    expect(find.descendant(of: validation, matching: find.text('Total à payer')), findsOneWidget);
    expect(find.descendant(of: validation, matching: find.text('7 500 FCFA')), findsWidgets);

    Finder boutonEnvoi() => find.widgetWithText(FilledButton, 'Envoyer en cuisine');
    // Aucun numéro de table, envoi possible directement
    expect(find.descendant(of: validation, matching: find.byType(TextField)), findsNothing);
    expect(find.descendant(of: validation, matching: find.textContaining('Table')), findsNothing);
    expect(tester.widget<FilledButton>(boutonEnvoi()).onPressed, isNotNull);

    // Envoi en cuisine (3 burgers = 7 500 FCFA)
    await tester.ensureVisible(boutonEnvoi());
    await tester.tap(boutonEnvoi());
    await tester.pumpAndSettle();
    expect(find.byType(ValidationCommandeSheet), findsNothing); // tiroir fermé
    expect(repo.envoyes, hasLength(1));
    expect(repo.envoyes.single.type, TypeCommande.emporter);
    expect(find.textContaining('n°7 envoyée en cuisine'), findsOneWidget);
    expect(find.text('Touchez un produit pour l’ajouter'), findsOneWidget);

    // Le compteur s'est incrémenté
    expect(find.text('7 500 FCFA'), findsOneWidget);
    expect(find.text('Encaissé 0 FCFA'), findsOneWidget);
    // À emporter en cuisine : rien « à encaisser » (le client paie au retrait)
    expect(find.textContaining('À encaisser'), findsNothing);

    // Onglet Mes commandes
    await tester.tap(find.text('Mes commandes').last);
    await tester.pumpAndSettle();
    expect(find.text('À emporter'), findsOneWidget);
    expect(find.text('Envoyée'), findsOneWidget);
    expect(find.text('Paiement au retrait'), findsOneWidget);
    expect(find.textContaining('Récupérer l’argent'), findsNothing);
    // Détail des articles sur la carte (plus seulement « 3 articles »)
    expect(find.text('3× Burger classique'), findsOneWidget);
    expect(find.text('3 articles'), findsNothing);

    // Le manager encaisse en espèces : reçu en temps réel, sans action de la serveuse
    repo.encaisserParManager(repo.envoyes.single.idCommande, ModePaiement.espece);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Encaissé 7 500 FCFA'), findsOneWidget);
    expect(find.text('Espèces'), findsOneWidget);

    // Laisse expirer le minuteur d'actualisation avant la fin du test
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('détail : descendre à 0 retire l’article et ferme le tiroir quand le panier est vide',
      (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_FausseSession.new),
        commandeRepositoryProvider.overrideWithValue(_FauxRepo()),
        suggestionRepositoryProvider.overrideWithValue(_FauxSuggestionRepo()),
        sharedPreferencesProvider.overrideWithValue(_preferences),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Frites'));
    await tester.tap(find.text('Frites'));
    await tester.pump();
    await tester.tap(find.text('2 articles · Voir le détail'));
    await tester.pumpAndSettle();

    final feuille = find.byType(DetailPanierSheet);
    await tester.tap(find.descendant(of: feuille, matching: find.byTooltip('Retirer un')));
    await tester.pump();
    expect(find.descendant(of: feuille, matching: find.text('1')), findsOneWidget);
    await tester.tap(find.descendant(of: feuille, matching: find.byTooltip('Retirer un')));
    await tester.pumpAndSettle();

    expect(find.byType(DetailPanierSheet), findsNothing); // tiroir fermé
    expect(find.text('Touchez un produit pour l’ajouter'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Menu Top : une seule proposition, à la validation, avec le pourboire de la serveuse',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FauxRepo();
    final moteur = _SuggestionFrites();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_FausseSession.new),
        commandeRepositoryProvider.overrideWithValue(repo),
        suggestionRepositoryProvider.overrideWithValue(moteur),
        sharedPreferencesProvider.overrideWithValue(_preferences),
        pourboireProvider.overrideWith((ref) async => const PourboireSolde(
              solde: 0,
              jourFcfa: 0,
              produitsJour: 0,
              montantParProduit: 10,
              transactions: [],
            )),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();

    // Ajouter des articles ne coupe plus la serveuse : aucun appel au moteur.
    await tester.tap(find.text('Coca-Cola 33 cl'));
    await tester.tap(find.text('Burger classique'));
    await tester.pumpAndSettle();
    expect(moteur.appels, isEmpty);
    expect(find.text('Le client accepte'), findsNothing);

    // « Valider » : une proposition, déclencheur = dernier article ajouté.
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(moteur.appels, [
      ['c', 'b'],
    ]);
    expect(find.text('Frites'), findsWidgets);
    expect(find.text('Pour vous'), findsOneWidget);
    expect(find.text('+10 FCFA'), findsOneWidget);

    await tester.ensureVisible(find.text('Le client accepte'));
    await tester.tap(find.text('Le client accepte'));
    await tester.pumpAndSettle();

    // Puis le tunnel normal : choix du type et envoi, frites comprises.
    await tester.tap(find.byKey(const ValueKey('choix-surPlace')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Envoyer en cuisine'));
    await tester.tap(find.text('Envoyer en cuisine'));
    await tester.pumpAndSettle();
    expect(repo.envoyes, hasLength(1));
    expect([for (final l in repo.envoyes.single.lignes) l.produit.id]..sort(), ['b', 'c', 'f']);

    // Nouvelle commande : une nouvelle proposition possible, toujours à la validation.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coca-Cola 33 cl'));
    await tester.pumpAndSettle();
    expect(moteur.appels, hasLength(1));
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(moteur.appels, hasLength(2));
    expect(find.text('Le client accepte'), findsNothing); // rien à proposer sans burger
    expect(find.byKey(const ValueKey('choix-surPlace')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('défis : la page s\'ouvre à l\'entrée, une fois ; « + Burger » remplit la commande', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final maintenant = DateTime(2026, 12, 23, 19, 30);
    final defis = MesDefis(eligible: true, bonusJourCfa: 0, defis: [
      Defi(
        id: 'd1',
        libelle: '',
        quantite: 10,
        vendus: 4,
        debut: DateTime(2026, 12, 23, 19),
        fin: DateTime(2026, 12, 23, 20),
        bonusCfa: 1000,
        mode: ModeDefi.chacune,
        produits: const [ProduitDefi(id: 'b', nom: 'Burger classique')],
        paliers: const [PalierDefi(seuil: 5, bonusCfa: 200)],
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_FausseSession.new),
        commandeRepositoryProvider.overrideWithValue(_FauxRepo()),
        suggestionRepositoryProvider.overrideWithValue(_FauxSuggestionRepo()),
        sharedPreferencesProvider.overrideWithValue(_preferences),
        mesDefisProvider.overrideWith(() => _FauxDefis(defis)),
        maintenantDefisProvider.overrideWith((ref) => maintenant),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Mes défis du jour'), findsOneWidget);
    expect(find.text('DÉFI DU MOMENT'), findsOneWidget);

    // Toucher la carte : détails et récompenses.
    await tester.tap(find.text('DÉFI DU MOMENT'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Récompenses'), findsOneWidget);
    expect(find.text('Palier : 5 ventes'), findsOneWidget);
    expect(find.text('Objectif : 10 ventes'), findsOneWidget);
    expect(find.text('Encore 1 vente'), findsOneWidget);

    // « + Burger classique » depuis la fiche : retour à la commande, article ajouté.
    expect(find.widgetWithText(FilledButton, 'Burger classique'), findsNWidgets(2)); // carte + fiche
    await tester.tap(find.widgetWithText(FilledButton, 'Burger classique').last);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Mes défis du jour'), findsNothing);
    expect(find.text('Burger classique ajouté à la commande'), findsOneWidget);
    expect(find.text('Défi 1'), findsOneWidget); // pastille sur la tuile : 1 vente avant le palier
    expect(tester.takeException(), isNull);
  });
}

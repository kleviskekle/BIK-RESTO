import 'dart:typed_data';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/di/providers.dart';
import 'package:resto_manager/core/notifications/alertes_sonores.dart';
import 'package:resto_manager/core/theme/app_theme.dart';
import 'package:resto_manager/core/utils/durees.dart';
import 'package:resto_manager/features/auth/domain/entities/employe.dart';
import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/features/auth/domain/entities/role_employe.dart';
import 'package:resto_manager/features/auth/presentation/controllers/session_controller.dart';
import 'package:resto_manager/features/manager/data/models/manager_models.dart';
import 'package:resto_manager/features/manager/domain/entities/achats_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/analyses.dart';
import 'package:resto_manager/features/manager/domain/entities/charges_fixes_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/arrete_caisse.dart';
import 'package:resto_manager/features/manager/domain/entities/benefices_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/catalogue_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/alertes_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/manager_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/rapport_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/suggestion_manager_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/ventes_entities.dart';
import 'package:resto_manager/features/manager/domain/repositories/manager_repository.dart';
import 'package:resto_manager/features/manager/presentation/pages/tableau_bord_manager_page.dart';
import 'package:resto_manager/features/serveuse/domain/entities/commande.dart';
import 'package:resto_manager/features/serveuse/domain/entities/panier.dart';
import 'package:resto_manager/features/serveuse/domain/entities/produit.dart';
import 'package:resto_manager/features/serveuse/domain/repositories/commande_repository.dart';
import 'package:resto_manager/features/serveuse/presentation/pages/prise_commande_page.dart';
import 'package:resto_manager/shared/domain/alertes_commandes.dart';
import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FausseAlerte implements AlertesSonores {
  final appels = <String>[];
  @override
  Future<void> bip() async => appels.add('bip');
  @override
  Future<void> sonnerie() async => appels.add('sonnerie');
  @override
  Future<void> vibrer() async => appels.add('vibration');

  /// Sources de l'alerte continue en cours (vide = silence).
  final enBoucle = <Object>{};
  @override
  Future<void> demarrerAlerteContinue(Object source, SonAlerte son) async {
    // Les vendeurs entendent le carillon doux, jamais la cloche de cuisine.
    expect(son, SonAlerte.carillonPret);
    if (enBoucle.isEmpty) appels.add('boucle');
    enBoucle.add(source);
  }

  @override
  Future<void> arreterAlerte(Object source) async {
    if (enBoucle.remove(source) && enBoucle.isEmpty) appels.add('stop');
  }

  @override
  void notifier({required String titre, String? corps}) {}

  @override
  Future<void> demanderPermissionNotifications() async {}
}

class _Session extends SessionController {
  _Session(this.role);
  final RoleEmploye role;
  @override
  Future<EtatSession> build() async => EmployeConnecte(
        Employe(id: 'e', nom: 'Awa', role: role, restaurantId: 'r'),
        const Restaurant(id: 'r', nom: 'Maquis Demo'),
      );
}

/// Commandes dont la cuisine change le statut ; chaque changement est
/// signalé comme un événement temps réel (postgres_changes).
class _Cuisine {
  final statuts = <String, StatutCommande>{'c1': StatutCommande.enAttente};
  final flux = StreamController<EvenementTempsReel>.broadcast();

  void changer(String id, StatutCommande s) {
    statuts[id] = s;
    flux.add(EvenementTempsReel.changement);
  }
}

class _RepoServeuse implements CommandeRepository {
  _RepoServeuse(this.cuisine, {this.type = TypeCommande.emporter});

  /// À emporter : encaissé au glissement ; sur place : argent récupéré plus tard.
  final TypeCommande type;
  final _Cuisine cuisine;

  @override
  Future<List<Produit>> listerProduits() async =>
      const [Produit(id: 'b', nom: 'Burger', prix: 2500, activiteId: 'ff', activiteNom: 'Fast-Food')];
  @override
  Future<CommandeCreee> envoyerCommande(Panier panier, {ModePaiement? modePaiement}) async =>
      const CommandeCreee(id: 'x', numero: 1, total: 0);
  @override
  Future<List<CommandeResume>> mesCommandesDuJour({int heures = 48}) async => [
        for (final e in cuisine.statuts.entries)
          CommandeResume(
            id: e.key,
            numero: 12,
            type: type,
            numTable: null,
            statut: e.value,
            total: 2500,
            nbArticles: 1,
            creeLe: DateTime(2026, 9, 28, 12),
            preteLe: e.value == StatutCommande.prete ? DateTime.now() : null,
            encaissee: e.value == StatutCommande.payee,
            modePaiement: e.value == StatutCommande.payee ? ModePaiement.mobileMoney : null,
            lignes: const [(2, 'Burger'), (1, 'Frites')],
          ),
      ];
  @override
  Stream<EvenementTempsReel> suivreMesCommandes(String restaurantId) => cuisine.flux.stream;

  final recuperations = <(String, ModePaiement)>[];
  @override
  Future<void> encaisserCommande(String commandeId, ModePaiement mode) async {}
  Future<CommandeCreee> venteDirecteExpress(Panier panier, ModePaiement mode) async =>
      const CommandeCreee(id: 'x', numero: 1, total: 0);
  @override
  Future<void> confirmerRecuperation(String commandeId, ModePaiement mode) async {
    recuperations.add((commandeId, mode));
    // Comme le serveur : récupérée + encaissée -> payée
    cuisine.changer(commandeId, StatutCommande.payee);
  }

  @override
  Future<void> demanderRemiseCaisse(String commandeId, int montant) async {}
}

class _RepoManager implements ManagerRepository {
  _RepoManager(this.cuisine);
  final _Cuisine cuisine;

  @override
  Future<List<CommandeManager>> commandes() async => [
        for (final e in cuisine.statuts.entries)
          ManagerModels.commande({
            'id': e.key,
            'numero': 12,
            'type_commande': 'sur_place',
            'num_table': null,
            'statut': e.value.code,
            'created_at': '2026-09-28T12:00:00+00:00',
            'total_cfa': 2500,
            'mode_paiement': null,
            'encaisse_le': null,
            'motif_annulation': null,
            'serveuse': 'Awa',
            'lignes': [],
          }),
      ];
  @override
  Stream<EvenementTempsReel> suivreChangements(String restaurantId) => cuisine.flux.stream;
  @override
  Future<BilanPoste> bilanPoste(String poste) async => ManagerModels.bilan(const {});
  @override
  Future<ReactiviteService> reactivite() async => ManagerModels.reactivite(const {});
  @override
  Future<List<SyntheseServeuse>> syntheseServeuses() async => const [];
  @override
  Future<List<SessionCaisse>> sessionsCaisse() async => const [];
  @override
  Future<List<ActiviteCatalogue>> catalogue() async => const [];
  @override
  Future<List<MembrePersonnel>> personnel() async => const [];
  @override
  Future<void> enregistrerUtilisateur(FicheUtilisateur fiche) async {}
  @override
  Future<void> reinitialiserPin(String utilisateurId, String pin) async {}
  @override
  Future<void> definirActif(String utilisateurId, bool actif) async {}
  @override
  Future<Analyses> analyses(DateTime debut, DateTime fin) async => ManagerModels.analyses(const {});
  @override
  Future<ArreteEnCours> arreteEnCours() async =>
      ManagerModels.arreteEnCours({'debut': '2026-09-28T00:00:00Z', 'fin': '2026-09-28T20:00:00Z'});
  @override
  Future<ArreteCaisse> cloturerArrete(Map<String, int> comptages) async => throw UnimplementedError();
  @override
  Future<List<ArreteCaisse>> historiqueArretes() async => const [];
  @override
  Future<void> encaisser(String commandeId, ModePaiement mode) async {}
  @override
  Future<void> annuler(String commandeId, String motif) async {}
  @override
  Future<void> modifier(String commandeId, Map<String, int> quantites) async {}
  @override
  Future<ResultatCloture> cloturer(String sessionId, int montantReel) async =>
      const ResultatCloture(theorique: 0, reel: 0, ecart: 0);
  @override
  Future<void> enregistrerArticle(ArticleCatalogue article) async {}
  @override
  Future<String> televerserImage(Uint8List octets, String extension) async => 'https://exemple.test/image.';

  @override
  Future<bool> supprimerArticle(String id) async => false;

  @override
  Future<List<CategorieAchat>> categoriesAchats() async => const [];
  @override
  Future<void> enregistrerAchat({required String categorieId, required int montant, String? note, required DateTime acheteLe}) async {}
  @override
  Future<void> supprimerAchat(String id) async {}
  @override
  Future<List<Achat>> listerAchatsAnnee() async => const [];
  @override
  Future<CategorieAchat> enregistrerCategorieAchat({required String nom, required String emoji}) async =>
      CategorieAchat(id: 'test', nom: nom, emoji: emoji, predefinies: false);

  @override
  Future<StatsChargesFixes> statsChargesFixes() async =>
      const StatsChargesFixes(totalCharges: 0, caMois: 0, joursEcoules: 1, moyenneJour: 0, parCharge: []);
  @override
  Future<void> enregistrerChargeFixe({String? id, required String libelle, required int montantMensuel, required int ordrePriorite}) async {}
  @override
  Future<void> supprimerChargeFixe(String id) async {}
  @override
  Future<AnalyseBenefices> analyseBenefices(DateTime debut, DateTime fin) async =>
      const AnalyseBenefices(resume: ResumeBenefices(caTotal: 0, coutTotal: 0, beneficeTotal: 0, margeMoyenne: 0), parProduit: [], parCategorie: []);
  @override
  Future<TotauxFinanciers> statsFinancieresPeriodes({String? restaurantId}) async =>
      const TotauxFinanciers(beneficeJour: 0, beneficeMois: 0, beneficeAnnee: 0, achatsJour: 0, achatsMois: 0, achatsAnnee: 0);
  @override
  Future<TableauBord> tableauBord({String? restaurantId}) async => ManagerModels.tableauBord(const {});
  @override
  Future<RapportMensuel> rapportMensuel(int annee, int mois, {String? restaurantId}) async =>
      ManagerModels.rapportMensuel({
        'annee': annee, 'mois': mois, 'restaurant_nom': '', 'ca': 0,
        'nb_commandes': 0, 'achats_total': 0, 'charges_fixes': 0,
        'benefice_net': 0, 'solde': 0, 'achats_par_categorie': [], 'charges_detail': [],
      });
  @override
  Future<List<PointTendance>> tendances30j({String? restaurantId}) async => const [];
  @override
  Future<RapportPeriode> rapportPeriode(DateTime debut, DateTime fin, {String? restaurantId}) async =>
      RapportPeriode(debut: debut, fin: fin, restaurantNom: '', ca: 0,
          nbCommandes: 0, achatsTotal: 0, achatParCategorie: const [],
          chargesFixes: 0, chargesDetail: const [], beneficeNet: 0, solde: 0);
  @override
  Future<List<Restaurant>> restaurantsAccessibles() async => const [];
  @override
  Future<SeuilsAlertes> mesSeuils() async =>
      const SeuilsAlertes(seuilAchatsMensuel: 0, alerteSoldeNegatif: false);
  @override
  Future<void> enregistrerSeuils(SeuilsAlertes seuils) async {}

  @override
  Future<String> enregistrerActivite(FicheActivite fiche) async => 'act-id';
  @override
  Future<void> supprimerActivite(String id) async {}
  @override
  Future<DateTime> marquerImprimee(String commandeId) async => DateTime.now();
  @override
  Future<void> validerRemiseCaisse(String commandeId) async {}
  @override
  Future<void> refuserRemiseCaisse(String commandeId) async {}
  @override
  Future<List<RemiseCaisseManager>> listeRemisesCaisse() async => const [];

  @override
  Future<List<CatalogueAchat>> cataloguesAchats() async => const [];
  @override
  Future<void> enregistrerCatalogueAchat({required String nom, required String emoji}) async {}
  @override
  Future<void> lierCategorieAuCatalogue({required String categorieId, String? catalogueId}) async {}
  @override
  Future<void> modifierCategorieAchat({required String id, required String nom, required String emoji}) async {}
  @override
  Future<List<PeriodeVentes>> ventesHistorique(String granularite, {int? annee}) async => const [];
  @override
  Future<List<SuppressionAchat>> listeSuppressionsAchats() async => const [];
  @override
  Future<List<SuggestionRegle>> listerSuggestionRegles() async => const [];
  @override
  Future<String> enregistrerSuggestionRegle(FicheSuggestionRegle fiche) async => '';
  @override
  Future<void> supprimerSuggestionRegle(String id) async {}
  @override
  Future<StatsSuggestions> statsSuggestions() async => const StatsSuggestions(
        nbSuggestions: 0,
        totalVentesCfa: 0,
        totalCommissionsCfa: 0,
        commissionsCrediteesCfa: 0,
        topPerformers: [],
      );
  @override
  Future<List<TopProduitSuggestion>> topProduitsSuggestions({String critere = 'conversion'}) async => [];
}

/// Laisse passer le regroupement des événements (300-400 ms) et le rechargement.
Future<void> _recevoir(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

void main() {
  group('Détection des changements de statut', () {
    EtatCommande e(String id, StatutCommande s) => EtatCommande(id, 7, TypeCommande.emporter, s);

    test('premier chargement : aucune alerte', () {
      final d = DetecteurTransitions();
      expect(d.analyser([e('a', StatutCommande.prete)]), isEmpty);
    });

    test('en attente -> en cuisine -> prête', () {
      final d = DetecteurTransitions()..analyser([e('a', StatutCommande.enAttente)]);
      expect(d.analyser([e('a', StatutCommande.enCuisine)]).single.alerte, TypeAlerte.enPreparation);
      expect(d.analyser([e('a', StatutCommande.prete)]).single.alerte, TypeAlerte.prete);
      expect(d.analyser([e('a', StatutCommande.prete)]), isEmpty); // pas de doublon
    });

    test('en attente -> prête directement : une seule alerte « prête »', () {
      final d = DetecteurTransitions()..analyser([e('a', StatutCommande.enAttente)]);
      expect(d.analyser([e('a', StatutCommande.prete)]).map((x) => x.alerte), [TypeAlerte.prete]);
    });

    test('durées lisibles', () {
      expect(Durees.court(const Duration(seconds: 45)), '45 s');
      expect(Durees.court(const Duration(seconds: 150)), '2 min 30 s');
      expect(Durees.court(const Duration(minutes: 9)), '9 min');
      expect(Durees.court(const Duration(minutes: 65)), '1 h 05');
    });

    test('commandes à récupérer : seulement « prête », la plus ancienne d’abord', () {
      CommandeResume c(String id, StatutCommande s, int minutes) => CommandeResume(
            id: id,
            numero: 1,
            type: TypeCommande.surPlace,
            numTable: null,
            statut: s,
            total: 0,
            nbArticles: 1,
            creeLe: DateTime(2026, 9, 28, 12),
            preteLe: DateTime(2026, 9, 28, 12, minutes),
          );
      final r = commandesARecuperer([
        c('recente', StatutCommande.prete, 20),
        c('recuperee', StatutCommande.recuperee, 1),
        c('ancienne', StatutCommande.prete, 5),
        c('cuisine', StatutCommande.enCuisine, 0),
      ]);
      expect(r.map((x) => x.id), ['ancienne', 'recente']);
    });

    test('nouvelle commande, servie, payée, annulée : pas d’alerte', () {
      final d = DetecteurTransitions()..analyser([e('a', StatutCommande.prete)]);
      expect(d.analyser([e('a', StatutCommande.servie), e('b', StatutCommande.enCuisine)]), isEmpty);
      expect(d.analyser([e('a', StatutCommande.payee), e('b', StatutCommande.annulee)]), isEmpty);
    });
  });

  testWidgets('serveuse : bip en préparation, puis verrou plein écran jusqu’au glissement de récupération',
      (tester) async {
    tester.view.physicalSize = const Size(390, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cuisine = _Cuisine();
    final sons = _FausseAlerte();
    final repo = _RepoServeuse(cuisine);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(() => _Session(RoleEmploye.serveuse)),
        commandeRepositoryProvider.overrideWithValue(repo),
        alertesSonoresProvider.overrideWithValue(sons),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();
    expect(sons.appels, isEmpty); // rien au chargement

    // La cuisine clique « Démarrer la cuisson »
    cuisine.changer('c1', StatutCommande.enCuisine);
    await _recevoir(tester);
    expect(sons.appels, ['bip']);
    expect(find.text('Commande n°12 en préparation'), findsOneWidget);

    // La cuisine clique « Prête »
    cuisine.changer('c1', StatutCommande.prete);
    await _recevoir(tester);
    // Sonnerie + vibration en boucle dès l'apparition du verrou
    expect(sons.appels, ['bip', 'boucle']);
    expect(sons.enBoucle, isNotEmpty);

    // Verrou plein écran : détails du plat, prise de commande inaccessible
    expect(find.text('Commande prête à récupérer'), findsOneWidget);
    expect(find.text('N°12'), findsOneWidget);
    expect(find.text('2×'), findsOneWidget);
    expect(find.text('Frites'), findsOneWidget);
    expect(find.text('Burger'), findsOneWidget); // uniquement dans le verrou
    expect(find.text('Valider'), findsNothing); // barre du panier masquée
    expect(find.text('Glisser pour confirmer la récupération'), findsOneWidget);
    // Montant à encaisser à la remise, mode de paiement (espèces par défaut)
    expect(find.text('À encaisser'), findsOneWidget);
    expect(find.text('2 500 FCFA'), findsWidgets);
    // Deux modes seulement : Espèces et Mobile Money (plus de Carte)
    expect(find.text('Carte'), findsNothing);
    expect(find.text('Espèces'), findsOneWidget);
    await tester.tap(find.text('Mobile Money'));
    await tester.pump();

    final poignee = find.byKey(const ValueKey('poignee-glisser'));
    // Glissement insuffisant : rien n'est confirmé, la poignée revient
    await tester.drag(poignee, const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(repo.recuperations, isEmpty);
    expect(find.text('Commande prête à récupérer'), findsOneWidget);
    expect(sons.enBoucle, isNotEmpty); // toujours en train de sonner

    // Glissement jusqu'au bout : récupération confirmée, écran libéré
    await tester.drag(poignee, const Offset(400, 0));
    await _recevoir(tester);
    expect(repo.recuperations, [('c1', ModePaiement.mobileMoney)]);
    expect(sons.enBoucle, isEmpty); // alerte coupée par le glissement
    expect(sons.appels, ['bip', 'boucle', 'stop']);
    expect(find.text('Commande prête à récupérer'), findsNothing);
    expect(find.text('Burger'), findsOneWidget); // tuile de la carte à nouveau visible
    // Compteur : la commande est passée de « à encaisser » à « encaissé »
    expect(find.text('Encaissé 2 500 FCFA'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('sur place : le glissement confirme la récupération, sans encaissement (payé à table)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cuisine = _Cuisine()..statuts['c1'] = StatutCommande.prete;
    final sons = _FausseAlerte();
    final repo = _RepoServeuse(cuisine, type: TypeCommande.surPlace);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(() => _Session(RoleEmploye.serveuse)),
        commandeRepositoryProvider.overrideWithValue(repo),
        alertesSonoresProvider.overrideWithValue(sons),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Commande prête à récupérer'), findsOneWidget);
    expect(find.byKey(const ValueKey('paiement-a-table')), findsOneWidget);
    expect(find.text('Mobile Money'), findsNothing); // pas de choix de paiement au comptoir
    expect(find.text('À encaisser'), findsNothing);
    await tester.drag(find.byKey(const ValueKey('poignee-glisser')), const Offset(400, 0));
    await _recevoir(tester);
    expect(repo.recuperations.single.$1, 'c1');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('serveuse : 3 commandes prêtes -> file « 1 sur 3 », alerte continue jusqu’à la dernière',
      (tester) async {
    tester.view.physicalSize = const Size(390, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cuisine = _Cuisine();
    cuisine.statuts
      ..['c1'] = StatutCommande.prete
      ..['c2'] = StatutCommande.prete
      ..['c3'] = StatutCommande.prete;
    final sons = _FausseAlerte();
    final repo = _RepoServeuse(cuisine);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(() => _Session(RoleEmploye.serveuse)),
        commandeRepositoryProvider.overrideWithValue(repo),
        alertesSonoresProvider.overrideWithValue(sons),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();

    final poignee = find.byKey(const ValueKey('poignee-glisser'));
    for (final (rang, restantes) in [(1, 3), (2, 2), (3, 1)]) {
      expect(find.text('Commande $rang sur 3'), findsOneWidget);
      expect(find.text('$restantes en attente'), findsOneWidget);
      expect(sons.enBoucle, isNotEmpty); // sonne tant qu'il en reste
      await tester.drag(poignee, const Offset(400, 0));
      await tester.pump(); // commande suivante affichée sans attendre le serveur
      if (restantes > 1) expect(find.text('Commande ${rang + 1} sur 3'), findsOneWidget);
      await _recevoir(tester);
    }

    expect(repo.recuperations.map((r) => r.$1), ['c1', 'c2', 'c3']);
    expect(sons.appels, ['boucle', 'stop']); // une seule boucle, coupée à la dernière
    expect(find.text('Commande prête à récupérer'), findsNothing); // retour à la prise de commande
    expect(find.text('Burger'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('manager : aucun bip ni écran quand la commande d\'une serveuse est prête', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cuisine = _Cuisine();
    final sons = _FausseAlerte();
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(() => _Session(RoleEmploye.manager)),
        managerRepositoryProvider.overrideWithValue(_RepoManager(cuisine)),
        // Ses propres commandes : aucune prête (la commande c1 est celle d'une serveuse).
        commandeRepositoryProvider.overrideWithValue(_RepoServeuse(_Cuisine())),
        alertesSonoresProvider.overrideWithValue(sons),
        sharedPreferencesProvider.overrideWithValue(preferences),
      ],
      child: MaterialApp(
      theme: AppTheme.clair(),
      // Animations réduites : le voyant « Live » ne pulse pas (pumpAndSettle).
      builder: (context, enfant) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: enfant!,
      ),
      home: const TableauBordManagerPage(),
    ),
    ));
    await tester.pumpAndSettle();

    cuisine.changer('c1', StatutCommande.enCuisine);
    await _recevoir(tester);
    expect(sons.appels, isEmpty);

    cuisine.changer('c1', StatutCommande.prete);
    await _recevoir(tester);
    expect(sons.appels, isEmpty); // ni sonnerie ni vibration
    expect(find.text('Commande #12 prête !'), findsNothing);
    expect(find.text("J'ai compris"), findsNothing);
    expect(find.textContaining('à retirer'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 40));
  });

  testWidgets('manager qui prend une commande : écran de récupération avec sonnerie',
      (tester) async {
    tester.view.physicalSize = const Size(390, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cuisine = _Cuisine();
    final sons = _FausseAlerte();
    final repo = _RepoServeuse(cuisine);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(() => _Session(RoleEmploye.manager)),
        commandeRepositoryProvider.overrideWithValue(repo),
        alertesSonoresProvider.overrideWithValue(sons),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
    ));
    await tester.pumpAndSettle();

    cuisine.changer('c1', StatutCommande.prete);
    await _recevoir(tester);
    // Ses propres commandes : l'écran sonne jusqu'au glissement « récupéré ».
    expect(find.text('Commande prête à récupérer'), findsOneWidget);
    expect(sons.enBoucle, isNotEmpty);

    await tester.drag(find.byKey(const ValueKey('poignee-glisser')), const Offset(400, 0));
    await _recevoir(tester);
    expect(repo.recuperations.map((r) => r.$1), ['c1']);
    expect(find.text('Commande prête à récupérer'), findsNothing);
    expect(sons.enBoucle, isEmpty);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('manager sur le tableau de bord : sa propre commande prête sonne jusqu\'au glissement',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cuisine = _Cuisine();
    final sons = _FausseAlerte();
    final repo = _RepoServeuse(cuisine);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(() => _Session(RoleEmploye.manager)),
        managerRepositoryProvider.overrideWithValue(_RepoManager(cuisine)),
        commandeRepositoryProvider.overrideWithValue(repo),
        alertesSonoresProvider.overrideWithValue(sons),
        sharedPreferencesProvider.overrideWithValue(preferences),
      ],
      child: MaterialApp(
        theme: AppTheme.clair(),
        builder: (context, enfant) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: enfant!,
        ),
        home: const TableauBordManagerPage(),
      ),
    ));
    await tester.pumpAndSettle();

    cuisine.changer('c1', StatutCommande.prete);
    await _recevoir(tester);
    expect(find.text('Commande prête à récupérer'), findsOneWidget);
    expect(sons.enBoucle, isNotEmpty);

    await tester.drag(find.byKey(const ValueKey('poignee-glisser')), const Offset(400, 0));
    await _recevoir(tester);
    expect(repo.recuperations.map((r) => r.$1), ['c1']);
    expect(sons.enBoucle, isEmpty);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 40));
  });

  for (final role in [RoleEmploye.admin]) {
    testWidgets('${role.name} qui prend une commande : écran de récupération sans sonnerie',
        (tester) async {
      tester.view.physicalSize = const Size(390, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cuisine = _Cuisine();
      final sons = _FausseAlerte();
      final repo = _RepoServeuse(cuisine);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(() => _Session(role)),
          commandeRepositoryProvider.overrideWithValue(repo),
          alertesSonoresProvider.overrideWithValue(sons),
        ],
        child: MaterialApp(theme: AppTheme.clair(), home: const PriseCommandePage()),
      ));
      await tester.pumpAndSettle();

      cuisine.changer('c1', StatutCommande.prete);
      await _recevoir(tester);
      // L'écran reste pour glisser « récupéré » et encaisser, mais en silence.
      expect(find.text('Commande prête à récupérer'), findsOneWidget);
      expect(sons.enBoucle, isEmpty);
      expect(sons.appels.where((a) => a == 'boucle'), isEmpty);

      await tester.drag(find.byKey(const ValueKey('poignee-glisser')), const Offset(400, 0));
      await _recevoir(tester);
      expect(repo.recuperations.map((r) => r.$1), ['c1']);
      expect(find.text('Commande prête à récupérer'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }
}

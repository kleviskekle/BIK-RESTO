import 'dart:typed_data';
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
import 'package:resto_manager/features/manager/data/models/manager_models.dart';
import 'package:resto_manager/features/manager/domain/entities/achats_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/benefices_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/charges_fixes_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/analyses.dart';
import 'package:resto_manager/features/manager/domain/entities/arrete_caisse.dart';
import 'package:resto_manager/features/manager/domain/entities/catalogue_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/alertes_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/manager_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/rapport_entities.dart';
import 'package:resto_manager/features/manager/domain/entities/ventes_entities.dart';
import 'package:resto_manager/features/manager/domain/repositories/manager_repository.dart';
import 'package:resto_manager/features/manager/presentation/pages/tableau_bord_manager_page.dart';
import 'package:resto_manager/features/manager/presentation/widgets/vue_tableau_bord.dart';
import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FausseSession extends SessionController {
  @override
  Future<EtatSession> build() async => const EmployeConnecte(
        Employe(id: 'm', nom: 'Fatou Manager', role: RoleEmploye.manager, restaurantId: 'r'),
        Restaurant(id: 'r', nom: 'Maquis Demo'),
      );
}

class _FauxRepo implements ManagerRepository {
  final encaissements = <String, ModePaiement>{};
  final clotures = <String, int>{};

  final tableauBordData = ManagerModels.tableauBord({
        'ca_encaisse': 125000,
        'nb_encaissees': 42,
        'nb_commandes': 47,
        'nb_en_cuisine': 3,
        'nb_annulees': 1,
        'montant_annule': 2500,
        'nb_a_encaisser': 1,
        'montant_a_encaisser': 5500,
        'par_activite': [
          {'activite': 'Fast-Food', 'montant': 80000},
          {'activite': 'Bar', 'montant': 30000},
          {'activite': 'Glacier', 'montant': 15000},
          {'activite': 'Brochettes', 'montant': 0},
          {'activite': 'Mini-Market', 'montant': 0},
        ],
        'par_mode': [
          {'mode': 'espece', 'montant': 90000, 'nombre': 30},
          {'mode': 'mobile_money', 'montant': 35000, 'nombre': 12},
        ],
        'par_serveuse': [
          {'serveuse': 'Awa Serveuse', 'montant': 125000, 'nombre': 42},
        ],
      });

  @override
  Future<List<CommandeManager>> commandes() async => [
        ManagerModels.commande({
          'id': 'c1',
          'numero': 4,
          'type_commande': 'sur_place',
          'num_table': '2',
          'statut': 'prete',
          'created_at': '2026-09-27T12:00:00+00:00',
          'total_cfa': 5500,
          'mode_paiement': null,
          'encaisse_le': null,
          'motif_annulation': null,
          'serveuse': 'Awa Serveuse',
          'emetteur_role': 'serveuse',
          'lignes': [
            {'produit_id': 'b', 'produit': 'Burger classique', 'quantite': 2, 'prix_unitaire': 2500, 'activite': 'Fast-Food', 'poste': 'cuisine'},
            {'produit_id': 'c', 'produit': 'Coca-Cola 33 cl', 'quantite': 1, 'prix_unitaire': 500, 'activite': 'Bar', 'poste': 'aucun'},
          ],
        }),
        ManagerModels.commande({
          'id': 'c2',
          'numero': 3,
          'type_commande': 'livraison_emporter',
          'num_table': null,
          'statut': 'payee',
          'created_at': '2026-09-27T11:40:00+00:00',
          'total_cfa': 3000,
          'mode_paiement': 'mobile_money',
          'encaisse_le': '2026-09-27T11:52:00+00:00',
          'motif_annulation': null,
          'serveuse': 'Awa Serveuse',
          'lignes': [
            {'produit_id': 'g', 'produit': 'Glace vanille', 'quantite': 2, 'prix_unitaire': 1500},
          ],
        }),
      ];

  @override
  Future<List<SessionCaisse>> sessionsCaisse() async => [
        ManagerModels.session({
          'id': 's1',
          'statut': 'ouverte',
          'heure_ouverture': '2026-09-27T08:00:00+00:00',
          'serveuse': 'Awa Serveuse',
          'nb_commandes': 42,
          'especes': 90000,
          'carte': 0,
          'mobile_money': 35000,
          'nb_non_encaissees': 0,
          'montant_non_encaisse': 0,
        }),
        ManagerModels.session({
          'id': 's0',
          'statut': 'validee_manager',
          'heure_ouverture': '2026-09-27T06:00:00+00:00',
          'heure_fermeture': '2026-09-27T07:30:00+00:00',
          'serveuse': 'Aminata',
          'manager': 'Fatou Manager',
          'nb_commandes': 3,
          'especes': 4000,
          'total_theorique': 4000,
          'total_reel': 3500,
          'ecart': -500,
        }),
      ];

  @override
  Future<void> encaisser(String commandeId, ModePaiement mode) async => encaissements[commandeId] = mode;

  @override
  Future<void> annuler(String commandeId, String motif) async {}

  @override
  Future<void> modifier(String commandeId, Map<String, int> quantites) async {}

  @override
  Future<ResultatCloture> cloturer(String sessionId, int montantReel) async {
    clotures[sessionId] = montantReel;
    return ResultatCloture(theorique: 90000, reel: montantReel, ecart: montantReel - 90000);
  }

  final articlesEnregistres = <ArticleCatalogue>[];
  final articlesSupprimes = <String>[];

  @override
  Future<List<ActiviteCatalogue>> catalogue() async => [
        ManagerModels.activite({
          'id': 'broch',
          'nom': 'Brochettes',
          'poste': 'grill',
          'visible_service': false,
          'articles': [
            {
              'id': 'p1',
              'nom': 'Brochette de boeuf',
              'prix': 500,
              'en_vente': true,
              'suivi_stock': true,
              'stock': 3
            },
            {'id': 'p2', 'nom': 'Pintade', 'prix': 4000, 'en_vente': true, 'suivi_stock': false, 'stock': 0},
          ],
        }),
        ManagerModels.activite({
          'id': 'ff',
          'nom': 'Fast-Food',
          'poste': 'cuisine',
          'visible_service': true,
          'articles': [],
        }),
      ];

  @override
  Future<void> enregistrerArticle(ArticleCatalogue article) async => articlesEnregistres.add(article);

  @override
  Future<String> televerserImage(Uint8List octets, String extension) async => 'https://exemple.test/image.';

  @override
  Future<bool> supprimerArticle(String id) async {
    articlesSupprimes.add(id);
    return true;
  }

  @override
  Future<List<MembrePersonnel>> personnel() async => [
        ManagerModels.membre({
          'id': 'u1',
          'nom': 'Seydou Brochettier',
          'prenom': 'Seydou',
          'nom_famille': 'Brochettier',
          'role': 'brochettier',
          'telephone': '70000006',
          'poste': 'grill',
          'actif': true,
          'modifiable': true,
          'en_service_depuis': '2026-09-27T08:00:00+00:00',
          'caisse_ouverte': false,
        }),
        ManagerModels.membre({
          'id': 'u2',
          'nom': 'Awa Serveuse',
          'prenom': 'Awa',
          'nom_famille': 'Serveuse',
          'role': 'serveuse',
          'telephone': null,
          'poste': null,
          'actif': true,
          'modifiable': true,
          'en_service_depuis': null,
          'caisse_ouverte': true,
        }),
        ManagerModels.membre({
          'id': 'u3',
          'nom': 'Fatou Manager',
          'role': 'manager',
          'telephone': '70000003',
          'actif': true,
          'modifiable': false, // son propre compte
        }),
      ];

  final fiches = <FicheUtilisateur>[];
  final pins = <String, String>{};
  final actifs = <String, bool>{};

  @override
  Future<void> enregistrerUtilisateur(FicheUtilisateur fiche) async => fiches.add(fiche);

  @override
  Future<void> reinitialiserPin(String utilisateurId, String pin) async => pins[utilisateurId] = pin;

  Map<String, int>? comptages;

  @override
  Future<ArreteEnCours> arreteEnCours() async => ManagerModels.arreteEnCours({
        'debut': '2026-09-28T00:00:00Z',
        'fin': '2026-09-28T22:00:00Z',
        'agents': [
          {
            'agent_id': 'a1',
            'nom': 'Awa Serveuse',
            'role': 'serveuse',
            'nb': 20,
            'especes': 45000,
            'mobile_money': 10000,
            'carte': 0,
            'total': 55000,
          },
          {
            'agent_id': 'a2',
            'nom': 'Seydou Brochettier',
            'role': 'brochettier',
            'nb': 8,
            'especes': 20000,
            'mobile_money': 0,
            'carte': 0,
            'total': 20000,
          },
        ],
        'non_encaissees': [
          {'nom': 'Awa Serveuse', 'nb': 1, 'montant': 5500},
        ],
      });

  @override
  Future<ArreteCaisse> cloturerArrete(Map<String, int> comptages) async {
    this.comptages = comptages;
    return ManagerModels.arrete({
      'id': 'ar1',
      'debut': '2026-09-28T00:00:00Z',
      'fin': '2026-09-28T22:00:00Z',
      'cloture_par': 'Fatou Manager',
      'nb_encaissements': 28,
      'total_encaisse': 75000,
      'total_especes': 65000,
      'total_mobile_money': 10000,
      'total_reel_especes': 65500,
      'ecart_total': 500,
      'nb_non_encaissees': 1,
      'montant_non_encaisse': 5500,
      'agents': [
        {'agent_id': 'a1', 'nom': 'Awa Serveuse', 'especes': 45000, 'reel': 44500, 'ecart': -500, 'mobile_money': 10000},
        {'agent_id': 'a2', 'nom': 'Seydou Brochettier', 'especes': 20000, 'reel': 21000, 'ecart': 1000},
      ],
    });
  }

  @override
  Future<List<ArreteCaisse>> historiqueArretes() async => const [];

  final periodesAnalysees = <(DateTime, DateTime)>[];

  @override
  Future<Analyses> analyses(DateTime debut, DateTime fin) async {
    periodesAnalysees.add((debut, fin));
    return ManagerModels.analyses({
      'resume': {'nb_commandes': 40, 'ca': 120000, 'encaisse': 100000, 'nb_annulees': 1, 'montant_annule': 2500},
      'produits': [
        {'produit': 'Burger classique', 'activite': 'Fast-Food', 'quantite': 30, 'ca': 75000},
        {'produit': 'Coca-Cola 33 cl', 'activite': 'Bar', 'quantite': 50, 'ca': 25000},
        {'produit': 'Saucisse', 'activite': 'Brochettes', 'quantite': 20, 'ca': 20000},
      ],
      'personnel': [
        {'nom': 'Awa Serveuse', 'role': 'serveuse', 'nb_commandes': 30, 'ca': 90000},
        {'nom': 'Seydou Brochettier', 'role': 'brochettier', 'nb_commandes': 10, 'ca': 30000},
      ],
      'creneaux': [
        {'debut': DateTime(2026, 9, 28, 13).toUtc().toIso8601String(), 'nb': 12, 'ca': 40000},
        {'debut': DateTime(2026, 9, 28, 20, 30).toUtc().toIso8601String(), 'nb': 9, 'ca': 30000},
        {'debut': DateTime(2026, 9, 28, 18).toUtc().toIso8601String(), 'nb': 3, 'ca': 9000},
      ],
      'modes': [
        {'mode': 'espece', 'nb': 25, 'montant': 60000},
        {'mode': 'mobile_money', 'nb': 15, 'montant': 40000},
      ],
      'annulations': [
        {
          'numero': 12,
          'created_at': '2026-09-28T12:00:00Z',
          'annulee_le': '2026-09-28T12:05:00Z',
          'total': 2500,
          'motif': 'Client parti',
          'annulee_par': 'Fatou Manager',
          'emetteur': 'Awa Serveuse',
        },
      ],
      'zones': [
        {'zone': 'Sur place', 'nb': 25, 'ca': 80000},
        {'zone': 'A emporter', 'nb': 15, 'ca': 40000},
      ],
    });
  }

  @override
  Future<void> definirActif(String utilisateurId, bool actif) async => actifs[utilisateurId] = actif;

  @override
  Future<BilanPoste> bilanPoste(String poste) async => ManagerModels.bilan({
        'activites': ['Brochettes'],
        'ca_vendu': 9500,
        'ca_encaisse': 5000,
        'nb_articles': 7,
        'articles': [
          {
            'produit': 'Brochette de boeuf',
            'quantite': 5,
            'montant': 2500,
            'suivi_stock': true,
            'stock': 3,
            'en_vente': true
          },
          {
            'produit': 'Pintade',
            'quantite': 2,
            'montant': 8000,
            'suivi_stock': false,
            'stock': 0,
            'en_vente': true
          },
        ],
      });

  @override
  Future<List<SyntheseServeuse>> syntheseServeuses() async => [
        ManagerModels.syntheseServeuse({
          'serveuse': 'Awa Serveuse',
          'nb_commandes': 14,
          'total_ventes': 53000,
          'encaisse': 45000,
          'especes': 40000,
          'a_encaisser': 8000,
          'nb_a_encaisser': 3,
          'nb_en_preparation': 2,
          'nb_pretes': 1,
        }),
      ];

  @override
  Future<ReactiviteService> reactivite() async => ManagerModels.reactivite({
        'nb_recuperees': 12,
        'delai_moyen_s': 150,
        'delai_median_s': 95,
        'delai_max_s': 540,
        'par_serveuse': [
          {'serveuse': 'Awa Serveuse', 'nb': 12, 'delai_moyen_s': 150},
        ],
        'en_attente': [
          {'numero': 21, 'serveuse': 'Awa Serveuse', 'depuis_s': 420},
        ],
      });

  @override
  Stream<EvenementTempsReel> suivreChangements(String restaurantId) => const Stream.empty();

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
  Future<TableauBord> tableauBord({String? restaurantId}) async => tableauBordData;
  @override
  Future<RapportMensuel> rapportMensuel(int annee, int mois, {String? restaurantId}) async =>
      ManagerModels.rapportMensuel({
        'annee': annee, 'mois': mois, 'restaurant_nom': 'Test', 'ca': 0,
        'nb_commandes': 0, 'achats_total': 0, 'charges_fixes': 0,
        'benefice_net': 0, 'solde': 0, 'achats_par_categorie': [], 'charges_detail': [],
      });
  @override
  Future<List<PointTendance>> tendances30j({String? restaurantId}) async => const [];
  @override
  Future<RapportPeriode> rapportPeriode(DateTime debut, DateTime fin, {String? restaurantId}) async =>
      RapportPeriode(debut: debut, fin: fin, restaurantNom: 'Test', ca: 0,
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
}

Future<_FauxRepo> _afficher(WidgetTester tester, Size taille) async {
  tester.view.physicalSize = taille;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = _FauxRepo();
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sessionControllerProvider.overrideWith(_FausseSession.new),
      managerRepositoryProvider.overrideWithValue(repo),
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
  // Ferme le dialogue palier CA déclenché par le CA élevé du faux repo
  if (find.text('Super ! 🚀').evaluate().isNotEmpty) {
    await tester.tap(find.text('Super ! 🚀').first);
    await tester.pumpAndSettle();
  }
  return repo;
}

void main() {
  testWidgets('manager sur ordinateur : tableau de bord, encaissement, clôture', (tester) async {
    // Écran haut : tout le tableau de bord (réactivité, bilan) est construit.
    final repo = await _afficher(tester, const Size(1280, 1800));

    // Tableau de bord : carte héro pleine largeur, grille de 4 sur ordinateur
    expect(find.text('125 000 FCFA'), findsWidgets);
    expect(find.text('Ticket moyen'), findsOneWidget);
    expect(find.text('Fast-Food'), findsOneWidget);
    expect(find.text('Live'), findsOneWidget); // 3 commandes en cuisine : voyant lumineux
    expect(colonnesKpi(1248), 4);
    expect(colonnesKpi(360), 2);
    final hero = tester.getRect(find.ancestor(of: find.text('Encaissé aujourd’hui'), matching: find.byType(SizedBox)).first);
    final ticket = tester.getRect(find.ancestor(of: find.text('Ticket moyen'), matching: find.byType(SizedBox)).first);
    expect(hero.width, greaterThan(ticket.width * 3)); // span complet

    // Commandes -> détail -> encaissement mobile money
    await tester.tap(find.text('Commandes').first);
    await tester.pumpAndSettle();
    expect(find.text('Table 2 · Awa Serveuse'), findsOneWidget);
    await tester.tap(find.text('Table 2 · Awa Serveuse'));
    await tester.pumpAndSettle();
    expect(find.text('Commande n°4'), findsOneWidget);
    // Détail informatif : encaissement et modification réservés au vendeur.
    expect(find.text('Espèces'), findsNothing);
    expect(find.text('Mobile Money'), findsNothing);
    expect(find.text('Modifier'), findsNothing);
    expect(find.text('Annuler la commande'), findsOneWidget);
    expect(find.text('Awa Serveuse (Service)'), findsOneWidget);
    expect(find.text('2 500 FCFA l’unité · ➔ Cuisine'), findsOneWidget);
    expect(find.text('Burger classique  ➔  Cuisine'), findsOneWidget);
    expect(find.text('Coca-Cola 33 cl  ➔  Vente directe comptoir'), findsOneWidget);
    expect(find.byKey(const ValueKey('total-detail-commande')), findsOneWidget);
    await tester.tap(find.byTooltip('Fermer'));
    await tester.pumpAndSettle();
    expect(repo.encaissements, isEmpty);

    // Caisses : arrêté par agent (qui a perçu les fonds), comptage, écarts, clôture
    await tester.tap(find.text('Caisses').first);
    await tester.pumpAndSettle();
    expect(find.text('Arrêté de caisse — période en cours'), findsOneWidget);
    expect(find.text('75 000 FCFA'), findsWidgets); // total encaissé de la période
    expect(find.textContaining('commande(s) non encaissée(s)'), findsOneWidget); // reportées
    final bouton = find.byKey(const ValueKey('cloturer-journee'));
    expect(tester.widget<FilledButton>(bouton).onPressed, isNull); // rien compté
    await tester.enterText(find.byKey(const ValueKey('comptage-a1')), '44500');
    await tester.pump();
    expect(find.text('Manquant 500 FCFA'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('comptage-a2')), '21000');
    await tester.pump();
    expect(find.text('Surplus 1 000 FCFA'), findsOneWidget);
    await tester.ensureVisible(bouton);
    await tester.tap(bouton);
    await tester.pumpAndSettle();
    expect(find.text('Valider et clôturer la journée ?'), findsOneWidget);
    await tester.tap(find.text('Clôturer'));
    await tester.pumpAndSettle();
    expect(repo.comptages, {'a1': 44500, 'a2': 21000});
    expect(find.text('Rapport de clôture'), findsOneWidget);
    expect(find.byKey(const ValueKey('ecart-rapport')), findsOneWidget);
    await tester.tap(find.text('Terminer'));
    await tester.pumpAndSettle();

    // Catalogue : ajout d'un article Brochettes
    await tester.tap(find.text('Catalogue').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('comptoir uniquement'), findsOneWidget);
    await tester.tap(find.text('Ajouter').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, "Nom de l'article"), 'Ailes de poulet');
    await tester.enterText(find.widgetWithText(TextField, "Prix d'achat *"), '800');
    await tester.enterText(find.widgetWithText(TextField, 'Prix de vente *'), '1500');
    await tester.pump();
    // Émoji suggéré en temps réel ; auto-insertion (aperçu), position « Fin »
    expect(find.byKey(const ValueKey('suggestion-🍗')), findsOneWidget);
    expect(find.text('Sera enregistré : 🍗 Ailes de poulet'), findsOneWidget);
    await tester.ensureVisible(find.text('Fin'));
    await tester.tap(find.text('Fin'));
    await tester.pumpAndSettle();
    expect(find.text('Sera enregistré : Ailes de poulet 🍗'), findsOneWidget);
    await tester.ensureVisible(find.text("Créer l'article"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Créer l'article"));
    await tester.pumpAndSettle();
    expect(repo.articlesEnregistres.single.nom, 'Ailes de poulet 🍗');
    expect(repo.articlesEnregistres.single.prix, 1500);
    expect(repo.articlesEnregistres.single.activiteId, 'broch');

    // Catalogue : suppression (archivage) d'un article
    await tester.tap(find.text('Pintade'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Supprimer'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    await tester.pumpAndSettle();
    expect(repo.articlesSupprimes, ['p2']);
    expect(find.textContaining('archivé'), findsOneWidget);

    // Gestion des utilisateurs : liste, numéros, comptes non modifiables
    await tester.tap(find.text('Utilisateurs').first);
    await tester.pumpAndSettle();
    expect(find.text('Gestion des utilisateurs'), findsOneWidget);
    expect(find.text('3 comptes · 3 actifs'), findsOneWidget);
    expect(find.text('Seydou Brochettier'), findsOneWidget);
    expect(find.text('Brochettier · reçoit : Brochettes'), findsOneWidget);
    expect(find.text('70 00 00 06'), findsOneWidget);
    expect(find.text('Aucun numéro : connexion impossible'), findsOneWidget);
    expect(find.byTooltip('Actions'), findsNWidgets(2)); // pas d'action sur son propre compte

    // Création d'un employé : validation locale puis envoi
    await tester.tap(find.text('Nouvel employé'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Créer le compte'));
    await tester.pumpAndSettle();
    expect(find.text('Indiquez le prénom.'), findsOneWidget);
    expect(repo.fiches, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('champ-prenom')), 'Aïcha');
    await tester.enterText(find.byKey(const ValueKey('champ-nom')), 'Koné');
    await tester.tap(find.byKey(const ValueKey('champ-role')));
    await tester.pumpAndSettle();
    expect(find.text('Administration'), findsNothing); // le manager ne crée pas d'admin
    await tester.tap(find.text('Service').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('champ-telephone-employe')), '71122334');
    await tester.enterText(find.byKey(const ValueKey('champ-pin-initial')), '482913');
    await tester.tap(find.text('Créer le compte'));
    await tester.pumpAndSettle();
    expect(repo.fiches.single.prenom, 'Aïcha');
    expect(repo.fiches.single.nom, 'Koné');
    expect(repo.fiches.single.role, RoleEmploye.serveuse);
    expect(repo.fiches.single.telephone, '71122334');
    expect(repo.fiches.single.pin, '482913');
    expect(find.text('Aïcha Koné a été créé.'), findsOneWidget);

    // Réinitialisation du PIN puis désactivation de Seydou
    await tester.tap(find.byTooltip('Actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Réinitialiser le PIN'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('champ-nouveau-pin')), '2468');
    await tester.tap(find.text('Enregistrer').last);
    await tester.pumpAndSettle();
    expect(repo.pins, {'u1': '2468'});
    await tester.tap(find.byTooltip('Actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Désactiver le compte'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Désactiver'));
    await tester.pumpAndSettle();
    expect(repo.actifs, {'u1': false});

    // Tableau de bord : bilan Brochettes
    await tester.tap(find.text('Tableau de bord').first);
    await tester.pumpAndSettle();
    expect(find.text('Bilan du poste Brochettes'), findsOneWidget);
    // Encaissements par serveuse : encaissé vs à encaisser
    expect(find.text('Encaissements par serveuse'), findsOneWidget);
    expect(find.text('Encaissé 45 000 FCFA'), findsWidgets);
    expect(find.text('À encaisser 8 000 FCFA'), findsWidgets);
    expect(find.text('1 prête à récupérer'), findsOneWidget);
    // Réactivité : délai moyen 2 min 30 s, plat N°21 en attente depuis 7 min
    expect(find.text('Réactivité du service (prête → récupérée)'), findsOneWidget);
    expect(find.text('2 min 30 s'), findsWidgets);
    expect(find.text('9 min'), findsOneWidget);
    expect(find.text('N°21 · Awa Serveuse'), findsOneWidget);
    expect(find.text('depuis 7 min'), findsOneWidget);
    expect(find.text('9 500 FCFA'), findsOneWidget);
    expect(find.text('3 (bas)'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('analyses : période, tops, équipes, heures de pointe, modes, annulations, zones', (tester) async {
    final repo = await _afficher(tester, const Size(1280, 3000));
    await tester.tap(find.text('Analyses').first);
    await tester.pumpAndSettle();

    // Indicateurs et période « Aujourd'hui » par défaut
    expect(find.textContaining('Le '), findsWidgets);
    expect(find.text('120 000 FCFA'), findsOneWidget);
    expect(find.text('3 000 FCFA'), findsWidgets); // ticket moyen 120 000 / 40

    // Podium global : quantité, CA, % du volume (100 articles)
    expect(find.text('Meilleurs produits'), findsOneWidget);
    expect(find.textContaining('Bar · 50 vendus · 50,0 % du volume'), findsOneWidget);
    // Tops par activité
    expect(find.text('Tops par activité'), findsOneWidget);
    expect(find.text('Brochettes'), findsWidgets);

    // Équipes : tri par nombre de commandes
    await tester.tap(find.descendant(
      of: find.byWidgetPredicate((w) => w is SegmentedButton),
      matching: find.text('Commandes'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('30 cmd'), findsOneWidget);

    // Heures de pointe
    expect(find.text('Pics à 13h00 et 20h30'), findsOneWidget);
    // Modes de règlement : 60 % espèces, 40 % mobile money
    expect(find.text('60 %'), findsOneWidget);
    expect(find.text('40 %'), findsOneWidget);
    // Annulations avec motif et responsable
    expect(find.text('« Client parti »'), findsOneWidget);
    expect(find.textContaining('Annulée par Fatou Manager'), findsOneWidget);
    // Zones
    expect(find.text('Panier moyen par zone'), findsOneWidget);
    expect(find.text('À emporter'), findsWidgets);

    // Changement de période : nouvelle requête (mois en cours)
    await tester.tap(find.ancestor(
      of: find.text('Ce mois'),
      matching: find.byType(ChoiceChip),
    ));
    await tester.pumpAndSettle();
    final (debut, fin) = repo.periodesAnalysees.last;
    expect(debut.day, 1);
    expect(fin.difference(debut).inDays, inInclusiveRange(28, 31));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 31));
  });

  test('périodes d’analyse et calculs', () {
    final mercredi = DateTime(2026, 9, 30, 15);
    final semaine = PeriodeAnalyse.pour(TypePeriode.semaine, mercredi);
    expect(semaine.debut, DateTime(2026, 9, 28)); // lundi
    expect(semaine.fin, DateTime(2026, 10, 5));
    final trimestre = PeriodeAnalyse.pour(TypePeriode.trimestre, mercredi);
    expect(trimestre.debut, DateTime(2026, 7));
    expect(trimestre.fin, DateTime(2026, 10));
    final perso = PeriodeAnalyse.pour(TypePeriode.personnalisee, mercredi,
        du: DateTime(2026, 9, 1), au: DateTime(2026, 9, 15));
    expect(perso.fin, DateTime(2026, 9, 16)); // dernier jour inclus
    expect(formaterDemiHeure(41), '20h30');
  });

  testWidgets('commandes : synthèse et cartes propres à chaque onglet', (tester) async {
    await _afficher(tester, const Size(1280, 1000));
    await tester.tap(find.text('Commandes').first);
    await tester.pumpAndSettle();

    // À encaisser : total restant, badge, bouton « Encaisser » direct
    expect(find.text('Total restant à encaisser'), findsOneWidget);
    expect(find.text('1 commande'), findsOneWidget);
    expect(find.text('2× Burger classique'), findsOneWidget);
    expect(find.text('À encaisser'), findsWidgets);
    // Suivi uniquement : l'encaissement se fait par le vendeur
    expect(find.byKey(const ValueKey('encaisser-rapide-c1')), findsNothing);

    // En cuisine : valeur en cuisine, statut d'avancement, attente, plats, aucune action de cuisson
    await tester.tap(find.textContaining('En cuisine ('));
    await tester.pumpAndSettle();
    expect(find.text('Valeur en cuisine'), findsOneWidget);
    expect(find.text('Prête · à servir'), findsOneWidget);
    expect(find.byKey(const ValueKey('attente-c1')), findsOneWidget);
    expect(find.text('1× Coca-Cola 33 cl'), findsOneWidget);
    expect(find.text('Démarrer la cuisson'), findsNothing);
    expect(find.byKey(const ValueKey('encaisser-rapide-c1')), findsNothing);

    // Encaissées : total encaissé, mode et heure d'encaissement
    await tester.tap(find.textContaining('Encaissées ('));
    await tester.pumpAndSettle();
    expect(find.text('Total encaissé aujourd’hui'), findsOneWidget);
    expect(find.text('2× Glace vanille'), findsOneWidget);
    expect(find.textContaining('Mobile Money · encaissée à'), findsOneWidget);
    expect(find.text('Payée'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('manager sur téléphone : les 3 vues s’affichent sans débordement', (tester) async {
    await _afficher(tester, const Size(360, 800));
    expect(tester.takeException(), isNull, reason: 'Tableau de bord');
    // Sections 1-3 directement dans la NavigationBar (tooltip = libellé)
    for (final section in ['Commandes', 'Caisses', 'Catalogue']) {
      await tester.tap(find.byTooltip(section).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: section);
    }
    // Sections 4+ dans le menu « Plus » (bottom sheet, pas de tooltip direct)
    var labelPlus = 'Plus'; // label initial du 5e onglet de navigation
    for (final section in ['Utilisateurs', 'Analyses', 'Achats', 'Charges fixes']) {
      await tester.tap(find.byTooltip(labelPlus).last); // ouvre le bottom sheet
      await tester.pumpAndSettle();
      final item = find.widgetWithText(ListTile, section).last;
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item); // sélectionne dans le sheet
      await tester.pumpAndSettle();
      labelPlus = section; // le 5e onglet affiche désormais cette section
      expect(tester.takeException(), isNull, reason: section);
    }
    await tester.pumpWidget(const SizedBox());
    unawaited(Future<void>.value());
  });
}

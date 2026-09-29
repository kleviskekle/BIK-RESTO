import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/errors/failures.dart';
import 'package:resto_manager/core/router/app_router.dart';
import 'package:resto_manager/features/auth/domain/entities/employe.dart';
import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/features/auth/domain/entities/role_employe.dart';
import 'package:resto_manager/features/auth/presentation/controllers/session_controller.dart';
import 'package:resto_manager/features/cuisine/data/models/commande_cuisine_model.dart';
import 'package:resto_manager/features/cuisine/domain/entities/commande_cuisine.dart';
import 'package:resto_manager/features/manager/data/models/manager_models.dart';
import 'package:resto_manager/features/manager/domain/entities/manager_entities.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Map<String, dynamic> _commande({String statut = 'en_attente', String? encaisse, String? mode}) => {
      'id': 'c1',
      'numero': 4,
      'type_commande': 'sur_place',
      'num_table': '2',
      'statut': statut,
      'created_at': '2026-09-27T12:00:00+00:00',
      'total_cfa': 5500,
      'mode_paiement': mode,
      'encaisse_le': encaisse,
      'motif_annulation': null,
      'serveuse': 'Awa Serveuse',
      'lignes': [
        {
          'produit_id': 'b',
          'produit': 'Burger classique',
          'quantite': 2,
          'prix_unitaire': 2500,
          'statut': 'prete'
        },
        {
          'produit_id': 'c',
          'produit': 'Coca-Cola 33 cl',
          'quantite': 1,
          'prix_unitaire': 500,
          'statut': 'prete'
        },
      ],
    };

void main() {
  group('Commande côté manager', () {
    test('non encaissée : modifiable et « à encaisser »', () {
      final c = ManagerModels.commande(_commande());
      expect(c.modifiable, isTrue);
      expect(c.correspond(FiltreCommandes.aEncaisser), isTrue);
      expect(c.lignes.first.sousTotal, 5000);
    });

    test('encaissée avant d’être servie : reste en cuisine, plus modifiable', () {
      final c = ManagerModels.commande(
          _commande(statut: 'en_cuisine', encaisse: '2026-09-27T12:05:00+00:00', mode: 'mobile_money'));
      expect(c.encaissee, isTrue);
      expect(c.modifiable, isFalse);
      expect(c.modePaiement, ModePaiement.mobileMoney);
      expect(c.correspond(FiltreCommandes.enCuisine), isTrue);
      expect(c.correspond(FiltreCommandes.encaissees), isTrue);
    });

    test('annulée : ni modifiable ni comptée comme encaissée', () {
      final c = ManagerModels.commande(_commande(statut: 'annulee'));
      expect(c.modifiable, isFalse);
      expect(c.correspond(FiltreCommandes.annulees), isTrue);
      expect(c.correspond(FiltreCommandes.encaissees), isFalse);
    });
  });

  group('Caisse', () {
    SessionCaisse session({int nonEncaissees = 0}) => ManagerModels.session({
          'id': 's1',
          'statut': 'ouverte',
          'heure_ouverture': '2026-09-27T08:00:00+00:00',
          'heure_fermeture': null,
          'serveuse': 'Awa Serveuse',
          'manager': null,
          'nb_commandes': 5,
          'especes': 12000,
          'carte': 3000,
          'mobile_money': 2500,
          'nb_non_encaissees': nonEncaissees,
          'montant_non_encaisse': nonEncaissees * 1000,
          'total_theorique': 0,
          'total_reel': 0,
          'ecart': 0,
        });

    test('écart = espèces comptées - espèces théoriques', () {
      expect(session().ecartPour(12000), 0);
      expect(session().ecartPour(11500), -500);
      expect(session().ecartPour(12200), 200);
    });

    test('clôture impossible tant qu’une commande n’est pas encaissée', () {
      expect(session().cloturable, isTrue);
      expect(session(nonEncaissees: 2).cloturable, isFalse);
    });

    test('message serveur des commandes non encaissées', () {
      final f = MetierFailure.depuisCodeServeur('COMMANDES_NON_ENCAISSEES:2');
      expect(f?.message, contains('2 commande(s)'));
    });
  });

  test('tableau de bord : ticket moyen et libellés des modes', () {
    final t = ManagerModels.tableauBord({
      'ca_encaisse': 10000,
      'nb_encaissees': 4,
      'nb_commandes': 6,
      'nb_en_cuisine': 1,
      'nb_annulees': 1,
      'montant_annule': 500,
      'nb_a_encaisser': 2,
      'montant_a_encaisser': 3000,
      'par_activite': [
        {'activite': 'Fast-Food', 'montant': 8000},
      ],
      'par_mode': [
        {'mode': 'espece', 'montant': 7000, 'nombre': 3},
        {'mode': 'mobile_money', 'montant': 3000, 'nombre': 1},
      ],
      'par_serveuse': [],
    });
    expect(t.ticketMoyen, 2500);
    expect(t.parMode.map((v) => v.libelle), ['Espèces', 'Mobile Money']);
  });

  test('écran de préparation : poste imposé par le serveur', () {
    final t = CommandeCuisineModel.tableauDepuisJson({'poste': 'cuisine', 'commandes': []});
    expect(t.posteImpose, PosteCuisine.cuisine);
    expect(CommandeCuisineModel.tableauDepuisJson({'poste': null, 'commandes': []}).posteImpose, isNull);
  });

  group('Catalogue, personnel et bilan', () {
    test('catalogue : articles rattachés à leur catégorie', () {
      final a = ManagerModels.activite({
        'id': 'broch',
        'nom': 'Brochettes',
        'poste': 'grill',
        'visible_service': false,
        'articles': [
          {'id': 'p', 'nom': 'Pintade', 'prix': 4000.0, 'en_vente': true, 'suivi_stock': true, 'stock': 6},
        ],
      });
      expect(a.libellePoste, 'préparé par le brochettier');
      expect(a.articles.single.activiteId, 'broch');
      expect(a.articles.single.prix, 4000);
    });

    test('personnel : rôle brochettier reconnu', () {
      final m = ManagerModels.membre({
        'id': 'u',
        'nom': 'Seydou Brochettier',
        'role': 'brochettier',
        'poste': 'grill',
        'actif': true,
        'en_service_depuis': null,
        'caisse_ouverte': true,
      });
      expect(m.role, RoleEmploye.brochettier);
      expect(m.enService, isFalse);
      expect(m.caisseOuverte, isTrue);
    });

    test('bilan : volumes et alerte de stock bas', () {
      final b = ManagerModels.bilan({
        'activites': ['Brochettes'],
        'ca_vendu': 6500,
        'ca_encaisse': 2000,
        'nb_articles': 9,
        'articles': [
          {
            'produit': 'Saucisse',
            'quantite': 6,
            'montant': 3000,
            'suivi_stock': true,
            'stock': 2,
            'en_vente': true
          },
          {
            'produit': 'Viande',
            'quantite': 3,
            'montant': 3500,
            'suivi_stock': false,
            'stock': 0,
            'en_vente': true
          },
        ],
      });
      expect(b.nbArticles, 9);
      expect(b.articles.first.stockBas, isTrue);
      expect(b.articles.last.stockBas, isFalse); // stock non suivi
    });
  });

  test('le manager peut ouvrir la vente au comptoir', () {
    const s = AsyncData<EtatSession>(EmployeConnecte(
      Employe(id: 'm', nom: 'Fatou', role: RoleEmploye.manager, restaurantId: 'r'),
      Restaurant(id: 'r', nom: 'Maquis Demo'),
    ));
    expect(redirection(s, Routes.serveuse), isNull);
    expect(redirection(s, Routes.admin), Routes.manager);
  });
}

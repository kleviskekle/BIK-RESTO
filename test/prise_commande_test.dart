import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/errors/failures.dart';
import 'package:resto_manager/core/utils/fcfa.dart';
import 'package:resto_manager/core/utils/texte.dart';
import 'package:resto_manager/features/serveuse/data/models/commande_models.dart';
import 'package:resto_manager/features/serveuse/domain/entities/commande.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/features/serveuse/domain/entities/panier.dart';
import 'package:resto_manager/features/serveuse/domain/entities/produit.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

const _burger = Produit(
  id: 'burger',
  nom: 'Burger classique',
  prix: 2500,
  activiteId: 'ff',
  activiteNom: 'Fast-Food',
);

const _coca = Produit(
  id: 'coca',
  nom: 'Coca-Cola 33 cl',
  prix: 500,
  activiteId: 'bar',
  activiteNom: 'Bar',
  suiviStock: true,
  stock: 2,
);

const _rupture = Produit(
  id: 'pain',
  nom: 'Pain',
  prix: 150,
  activiteId: 'mm',
  activiteNom: 'Mini-Market',
  suiviStock: true,
  stock: 0,
);

void main() {
  group('Panier', () {
    const vide = Panier(idCommande: 'c1');

    test('regroupe les ajouts par produit et calcule le total', () {
      final p = vide.ajouter(_burger).ajouter(_coca).ajouter(_burger);
      expect(p.lignes, hasLength(2));
      expect(p.quantiteDe('burger'), 2);
      expect(p.nbArticles, 3);
      expect(p.total, 2 * 2500 + 500);
    });

    test('ne dépasse pas le stock disponible', () {
      final p = vide.ajouter(_coca).ajouter(_coca).ajouter(_coca);
      expect(p.quantiteDe('coca'), 2);
    });

    test("n'ajoute pas un produit en rupture", () {
      expect(vide.ajouter(_rupture).estVide, isTrue);
    });

    test('retirer décrémente puis supprime la ligne', () {
      final p = vide.ajouter(_burger).ajouter(_burger);
      expect(p.retirer('burger').quantiteDe('burger'), 1);
      expect(p.retirer('burger').retirer('burger').estVide, isTrue);
      expect(vide.retirer('inconnu'), vide);
    });

    test("conserve l'ordre d'ajout des lignes", () {
      final p = vide.ajouter(_coca).ajouter(_burger).ajouter(_coca);
      expect(p.lignes.map((l) => l.produit.id), ['coca', 'burger']);
    });

    test('suivant : nouvel identifiant, panier vide, même type', () {
      final p = vide.avecType(TypeCommande.emporter).ajouter(_burger);
      final s = p.suivant('c2');
      expect(s.idCommande, 'c2');
      expect(s.estVide, isTrue);
      expect(s.type, TypeCommande.emporter);
    });
  });

  group('Codes métier du serveur', () {
    test('NON_CONNECTE -> session expirée', () {
      expect(MetierFailure.depuisCodeServeur('NON_CONNECTE'), isA<SessionExpireeFailure>());
    });

    test('STOCK_INSUFFISANT nomme le produit', () {
      final f = MetierFailure.depuisCodeServeur('STOCK_INSUFFISANT:Coca-Cola 33 cl');
      expect(f?.message, 'Stock insuffisant : Coca-Cola 33 cl.');
    });

    test('code inconnu -> null', () {
      expect(MetierFailure.depuisCodeServeur('duplicate key value'), isNull);
    });
  });

  group('Affichage des prix en entiers', () {
    test('un montant à décimales (1000.00) s’affiche sans décimales', () {
      final json = jsonDecode('{"prix_vente_cfa": 1000.00}') as Map<String, dynamic>;
      expect(Fcfa.formater(json['prix_vente_cfa'] as num), '1 000 FCFA');
      expect(Fcfa.formater(2500.4), '2 500 FCFA');
      expect(Fcfa.formater(150), '150 FCFA');
    });
  });

  group('Recherche d’articles', () {
    test('sans accents ni majuscules, mots dans n’importe quel ordre', () {
      expect(Texte.normaliser('  Bière GLAÇON Crème '), 'biere glacon creme');
      expect(Texte.correspond('Bière 65 cl', 'biere'), isTrue);
      expect(Texte.correspond('Brochette de bœuf', 'boeuf'), isFalse); // « œ » -> « o »
      expect(Texte.correspond('Brochette de bœuf', 'broch bo'), isTrue);
      expect(Texte.correspond('Ailes de poulet', 'poulet ail'), isTrue);
      expect(Texte.correspond('Coca-Cola 33 cl', 'fanta'), isFalse);
      expect(Texte.correspond('Coca-Cola', '   '), isTrue);
    });
  });

  group('Mes ventes du jour', () {
    CommandeResume cmd(
      int total, {
      bool encaissee = false,
      ModePaiement? mode,
      bool annulee = false,
      TypeCommande type = TypeCommande.surPlace,
      StatutCommande statut = StatutCommande.enAttente,
    }) =>
        CommandeResume(
          id: '$total',
          numero: 1,
          type: type,
          numTable: null,
          statut: annulee ? StatutCommande.annulee : statut,
          total: total,
          nbArticles: 1,
          creeLe: DateTime(2026, 9, 27),
          encaissee: encaissee,
          modePaiement: mode,
        );

    test('encaissé ; à encaisser = Sur place servies non payées seulement', () {
      final v = MesVentes.depuis([
        // À emporter : encaissée au retrait
        cmd(5000, encaissee: true, mode: ModePaiement.espece, type: TypeCommande.emporter, statut: StatutCommande.payee),
        cmd(2000, encaissee: true, mode: ModePaiement.mobileMoney, statut: StatutCommande.payee),
        // Sur place servie, argent pas encore récupéré
        cmd(3000, statut: StatutCommande.recuperee),
        // En cuisine (sur place ou à emporter) : pas encore dû
        cmd(1500),
        cmd(1200, type: TypeCommande.emporter, statut: StatutCommande.enCuisine),
        cmd(9999, annulee: true),
      ]);
      expect(v.total, 12700);
      expect(v.encaisse, 7000);
      expect(v.especes, 5000);
      expect(v.nbCommandes, 5);
      expect(v.aEncaisser, 3000);
      expect(v.nbAEncaisser, 1);
    });

    test('bouton « Récupérer l’argent » : sur place servie et non payée uniquement', () {
      expect(cmd(1, statut: StatutCommande.recuperee).argentARecuperer, isTrue);
      expect(cmd(2, statut: StatutCommande.prete).argentARecuperer, isTrue);
      expect(cmd(3, statut: StatutCommande.enCuisine).argentARecuperer, isFalse);
      expect(cmd(4, type: TypeCommande.emporter, statut: StatutCommande.prete).argentARecuperer, isFalse);
      expect(cmd(5, statut: StatutCommande.payee, encaissee: true).argentARecuperer, isFalse);
    });
  });

  group('Modèles', () {
    test('les montants numeric sont arrondis au franc', () {
      final p = ProduitModel.depuisJson({
        'id': 'x',
        'nom': 'Glace',
        'prix_vente_cfa': 500.0,
        'activite_id': 'g',
        'activite_nom': 'Glacier',
        'stock_actuel': 0,
        'suivi_stock': false,
      });
      expect(p.prix, 500);
    });

    test('résumé de commande', () {
      final c = CommandeModel.resumeDepuisJson({
        'id': 'x',
        'numero': 12,
        'type_commande': 'livraison_emporter',
        'num_table': null,
        'statut': 'prete',
        'total_cfa': 3500,
        'nb_articles': 3,
        'created_at': '2026-09-27T12:30:00+00:00',
      });
      expect(c.type, TypeCommande.emporter);
      expect(c.statut, StatutCommande.prete);
      expect(c.total, 3500);
    });
  });
}

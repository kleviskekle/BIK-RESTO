import 'package:resto_manager/features/manager/domain/entities/pourboires_equipe.dart';
import 'package:resto_manager/features/serveuse/domain/entities/pourboire.dart';
import 'package:resto_manager/features/serveuse/presentation/controllers/annonces_pourboire.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mon_pourboire : solde, jour et relevé lus depuis le serveur', () {
    final p = PourboireSolde.depuisJson({
      'solde': 30,
      'jour_cfa': 30,
      'produits_jour': 6,
      'montant_par_produit_cfa': 5,
      'transactions': [
        {
          'id': 'a',
          'type': 'annulation',
          'montant_cfa': -20,
          'nb_produits': -4,
          'description': 'Commande n°2 annulée',
          'cree_le': '2026-12-19T15:52:33Z',
          'commande_id': 'c2',
        },
        {
          'id': 'b',
          'type': 'pourboire',
          'montant_cfa': 25,
          'nb_produits': 5,
          'description': 'Commande n°1 · 5 produits',
          'cree_le': '2026-12-19T15:50:00Z',
          'commande_id': 'c1',
        },
      ],
    });
    expect(p.solde, 30);
    expect(p.produitsJour, 6);
    expect(p.montantParProduit, 5);
    expect(p.transactions.first.type, PourboireTransactionType.annulation);
    expect(p.transactions.first.estCredit, isFalse);
    expect(p.transactions.last.montantFcfa, 25);
  });

  test("pourboires_equipe : totaux de l'équipe", () {
    final e = PourboiresEquipe.depuisJson({
      'montant_par_produit_cfa': 5,
      'serveuses': [
        {'id': '1', 'nom': 'A', 'solde': 860, 'jour_cfa': 120, 'produits_jour': 24},
        {'id': '2', 'nom': 'B', 'solde': 910, 'jour_cfa': 95, 'dernier_paiement_le': null},
      ],
    });
    expect(e.totalSolde, 1770);
    expect(e.totalJour, 215);
    expect(e.serveuses.first.actif, isTrue);
    expect(e.serveuses.last.dernierPaiementLe, isNull);
  });

  test('pourboires déjà versés : total équipe et historique des remises', () {
    final e = PourboiresEquipe.depuisJson({
      'montant_par_produit_cfa': 15,
      'serveuses': [
        {'id': '1', 'nom': 'A', 'solde': 300, 'total_paye_cfa': 2500},
        {'id': '2', 'nom': 'B', 'solde': 0, 'total_paye_cfa': 1200},
      ],
    });
    expect(e.totalPaye, 3700);
    expect(e.totalSolde, 300);

    final r = RemisePourboire.depuisJson({
      'id': 'x',
      'utilisateur_id': '1',
      'serveuse': 'A',
      'montant_cfa': 2500,
      'remis_par': 'Klevis',
      'cree_le': '2026-12-20T18:30:00Z',
    });
    expect(r.montantFcfa, 2500);
    expect(r.remisPar, 'Klevis');
    expect(r.le!.toUtc(), DateTime.utc(2026, 12, 20, 18, 30));
  });

  test('palier du jour : progression et seuil', () {
    PourboireSolde avec(int produits) => PourboireSolde.depuisJson({
          'solde': 0,
          'jour_cfa': 0,
          'produits_jour': produits,
          'montant_par_produit_cfa': 15,
          'palier_produits': 30,
          'montant_au_dela_cfa': 25,
        });
    expect(avec(12).aPalier, isTrue);
    expect(avec(12).restantAvantPalier, 18);
    expect(avec(12).palierAtteint, isFalse);
    expect(avec(30).palierAtteint, isTrue);
    expect(avec(37).restantAvantPalier, 0);
    expect(avec(37).progressionPalier, 1.0);
    final sansPalier = PourboireSolde.depuisJson({'montant_par_produit_cfa': 15});
    expect(sansPalier.aPalier, isFalse);
  });

  test('gain affiché par produit : palier du jour et palier par prix', () {
    PourboireSolde avec(int produits, {bool eligible = true}) => PourboireSolde.depuisJson({
          'eligible': eligible,
          'produits_jour': produits,
          'montant_par_produit_cfa': 15,
          'palier_produits': 30,
          'montant_au_dela_cfa': 25,
          'seuil_prix_cfa': 5000,
          'montant_produit_cher_cfa': 40,
        });
    expect(avec(3).gainPour(500), 15);
    expect(avec(3).gainPour(5000), 40);
    expect(avec(31).gainPour(500), 25);
    expect(avec(31).gainPour(6000), 40);
    expect(avec(3, eligible: false).gainPour(500), 0);
  });

  PourboireSolde etat({int produits = 0, int ventes = 0, bool eligible = true}) =>
      PourboireSolde.depuisJson({
        'eligible': eligible,
        'produits_jour': produits,
        'ventes_jour_cfa': ventes,
        'montant_par_produit_cfa': 15,
        'palier_produits': 30,
        'montant_au_dela_cfa': 25,
        'palier_ventes_cfa': 25000,
      });

  test('messages : palier des 30 produits et caps de 25 000 F', () {
    expect(AnnoncesPourboire.calculer(etat(produits: 29, ventes: 24000),
        palierDejaAnnonce: false, niveauDejaAnnonce: 0), isEmpty);
    final a = AnnoncesPourboire.calculer(etat(produits: 31, ventes: 52000),
        palierDejaAnnonce: false, niveauDejaAnnonce: 0);
    expect(a, hasLength(2));
    expect(a.first.texte, contains('25 FCFA'));
    expect(a.last.texte, contains('50 000 FCFA'));
    expect(AnnoncesPourboire.calculer(etat(produits: 40, ventes: 60000),
        palierDejaAnnonce: true, niveauDejaAnnonce: 2), isEmpty);
    expect(AnnoncesPourboire.calculer(etat(produits: 40, ventes: 60000, eligible: false),
        palierDejaAnnonce: false, niveauDejaAnnonce: 0), isEmpty);
  });

  test('messages : une seule fois par palier et par jour, par employé', () async {
    SharedPreferences.setMockInitialValues({'pourboire_annonces_x_2026-12-18': ['1', '3']});
    final prefs = await SharedPreferences.getInstance();
    final annonces = AnnoncesPourboire(prefs);
    final jour = DateTime(2026, 12, 19, 20);
    expect(await annonces.aAfficher(etat(produits: 31, ventes: 26000), employeId: 'x', maintenant: jour),
        hasLength(2));
    expect(await annonces.aAfficher(etat(produits: 35, ventes: 30000), employeId: 'x', maintenant: jour),
        isEmpty);
    final suivant = await annonces.aAfficher(etat(produits: 36, ventes: 51000), employeId: 'x', maintenant: jour);
    expect(suivant.single.titre, 'Félicitations !');
    expect(await annonces.aAfficher(etat(produits: 31), employeId: 'y', maintenant: jour), hasLength(1));
    expect(prefs.getKeys().where((k) => k.endsWith('2026-12-18')), isEmpty);
  });

  group('pourboire en deux parts : restaurant et bière (091)', () {
    PourboireSolde deuxParts({int produitsResto = 0, int produitsBiere = 0}) => PourboireSolde.depuisJson({
          'eligible': true,
          'solde': 185,
          'jour_cfa': 205,
          'produits_jour': produitsResto + produitsBiere,
          'montant_par_produit_cfa': 10,
          'palier_produits': 30,
          'montant_au_dela_cfa': 25,
          'seuil_prix_cfa': 5000,
          'montant_produit_cher_cfa': 25,
          'restaurant': {
            'montant_par_produit_cfa': 10,
            'palier_produits': 30,
            'montant_au_dela_cfa': 25,
            'seuil_prix_cfa': 5000,
            'montant_produit_cher_cfa': 25,
            'jour_cfa': 55,
            'produits_jour': produitsResto,
          },
          'biere': {
            'montant_par_produit_cfa': 20,
            'palier_produits': 5,
            'montant_au_dela_cfa': 40,
            'seuil_prix_cfa': 0,
            'montant_produit_cher_cfa': 25,
            'jour_cfa': 150,
            'produits_jour': produitsBiere,
          },
          'activites_biere': ['bieres'],
          'transactions': [
            {
              'id': 't',
              'type': 'pourboire',
              'montant_cfa': 155,
              'montant_restaurant_cfa': 35,
              'montant_biere_cfa': 120,
              'nb_produits': 6,
              'description': 'Commande n°3 · 2 restaurant + 4 bières',
              'cree_le': '2026-12-22T15:23:03Z',
            },
          ],
        });

    test('lecture : un seul solde, détail par part', () {
      final p = deuxParts(produitsResto: 4, produitsBiere: 7);
      expect(p.separe, isTrue);
      expect(p.solde, 185);
      expect(p.restaurant.jourFcfa + p.biere!.jourFcfa, p.jourFcfa);
      expect(p.transactions.single.aDeuxParts, isTrue);
      expect(p.transactions.single.montantBiereFcfa, 120);
    });

    test('gain affiché selon la catégorie du produit', () {
      final p = deuxParts(produitsResto: 4, produitsBiere: 2);
      expect(p.gainPour(700, activiteId: 'bieres'), 20);
      expect(p.gainPour(700, activiteId: 'restaurant'), 10);
      expect(p.gainPour(700), 10);
      expect(p.gainPour(6000, activiteId: 'restaurant'), 25);
      // Palier bière atteint (5) : 40 F par bière ; le restaurant reste à 10 F.
      final apres = deuxParts(produitsResto: 4, produitsBiere: 6);
      expect(apres.gainPour(700, activiteId: 'bieres'), 40);
      expect(apres.gainPour(700, activiteId: 'restaurant'), 10);
    });

    test('base sans la migration 091 : une seule part comme avant', () {
      final p = PourboireSolde.depuisJson({'montant_par_produit_cfa': 15, 'produits_jour': 3});
      expect(p.separe, isFalse);
      expect(p.gainPour(700, activiteId: 'bieres'), 15);
      expect(p.restaurant.produitsJour, 3);
    });

    test('message quand le palier bière est atteint', () {
      final a = AnnoncesPourboire.calculer(deuxParts(produitsResto: 4, produitsBiere: 6),
          palierDejaAnnonce: false, niveauDejaAnnonce: 0);
      expect(a.single.titre, 'Bravo, palier bière atteint !');
      expect(a.single.texte, contains('40 FCFA'));
      expect(
          AnnoncesPourboire.calculer(deuxParts(produitsResto: 4, produitsBiere: 6),
              palierDejaAnnonce: false, niveauDejaAnnonce: 0, palierBiereDejaAnnonce: true),
          isEmpty);
    });

    test('gérant : réglages bière, catégories et gains du jour par part', () {
      final e = PourboiresEquipe.depuisJson({
        'montant_par_produit_cfa': 10,
        'biere': {'montant_par_produit_cfa': 20, 'palier_produits': 5, 'montant_au_dela_cfa': 40},
        'activites': [
          {'id': 'b', 'nom': 'BIERES', 'icone': '🍸', 'part': 'biere'},
          {'id': 'r', 'nom': 'RESTAURANT', 'part': 'restaurant'},
        ],
        'serveuses': [
          {'id': '1', 'nom': 'A', 'jour_cfa': 205, 'jour_restaurant_cfa': 55, 'jour_biere_cfa': 150},
          {'id': '2', 'nom': 'B', 'jour_cfa': 30, 'jour_restaurant_cfa': 10, 'jour_biere_cfa': 20},
        ],
      });
      expect(e.separe, isTrue);
      expect(e.biere!.montantParProduit, 20);
      expect(e.biere!.aPalier, isTrue);
      expect(e.restaurant.montantParProduit, 10);
      expect(e.activites.first.biere, isTrue);
      expect(e.activites.last.biere, isFalse);
      expect(e.totalJourRestaurant, 65);
      expect(e.totalJourBiere, 170);
      expect(PourboiresEquipe.depuisJson({'montant_par_produit_cfa': 10}).separe, isFalse);
    });
  });
}

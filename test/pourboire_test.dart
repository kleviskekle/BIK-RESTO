import 'package:resto_manager/features/manager/domain/entities/pourboires_equipe.dart';
import 'package:resto_manager/features/serveuse/domain/entities/pourboire.dart';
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
}

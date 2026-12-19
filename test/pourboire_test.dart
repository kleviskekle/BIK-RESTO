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
}

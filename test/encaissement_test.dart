// Tests unitaires : module encaissement
// Vérifie les règles métier de la classe CommandeManager et des modèles.
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/features/manager/data/models/manager_models.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

Map<String, dynamic> _baseCommande({
  String statut = 'en_attente',
  String? modePaiement,
  String? encaisseLe,
  String? motif,
}) =>
    {
      'id': 'cmd-1',
      'numero': 1,
      'type_commande': 'sur_place',
      'num_table': '3',
      'statut': statut,
      'created_at': '2026-09-29T10:00:00+00:00',
      'total_cfa': 12500,
      'mode_paiement': modePaiement,
      'encaisse_le': encaisseLe,
      'motif_annulation': motif,
      'serveuse': 'Awa',
      'emetteur_role': 'serveuse',
      'lignes': [
        {
          'produit_id': 'p1',
          'produit': 'Poulet braisé',
          'quantite': 2,
          'prix_unitaire': 5000,
          'activite': null,
          'poste': 'cuisine',
        },
        {
          'produit_id': 'p2',
          'produit': 'Coca-Cola',
          'quantite': 1,
          'prix_unitaire': 2500,
          'activite': 'Bar',
          'poste': 'aucun',
        },
      ],
    };

void main() {
  group('CommandeManager — parsing et règles métier', () {
    test('commande non encaissée : encaisseLe null, mode null', () {
      final c = ManagerModels.commande(_baseCommande());
      expect(c.encaisseLe, isNull);
      expect(c.modePaiement, isNull);
      expect(c.total, 12500);
      expect(c.lignes.length, 2);
    });

    test('commande encaissée espèces : modePaiement et encaisseLe renseignés', () {
      final c = ManagerModels.commande(_baseCommande(
        statut: 'payee',
        modePaiement: 'espece',
        encaisseLe: '2026-09-29T10:30:00+00:00',
      ));
      expect(c.modePaiement, ModePaiement.espece);
      expect(c.encaisseLe, isNotNull);
      expect(c.statut, StatutCommande.payee);
    });

    test('commande encaissée mobile money', () {
      final c = ManagerModels.commande(_baseCommande(
        statut: 'payee',
        modePaiement: 'mobile_money',
        encaisseLe: '2026-09-29T11:00:00+00:00',
      ));
      expect(c.modePaiement, ModePaiement.mobileMoney);
    });

    test('commande annulée : statut annulee, motif renseigné', () {
      final c = ManagerModels.commande(_baseCommande(
        statut: 'annulee',
        motif: 'Client parti sans payer',
      ));
      expect(c.statut, StatutCommande.annulee);
      expect(c.motifAnnulation, 'Client parti sans payer');
    });

    test('type_commande sur_place et emporter parsés correctement', () {
      final surPlace = ManagerModels.commande(_baseCommande());
      expect(surPlace.type, TypeCommande.surPlace);

      final emporter = ManagerModels.commande({
        ..._baseCommande(),
        'type_commande': 'livraison_emporter',
        'num_table': null,
      });
      expect(emporter.type, TypeCommande.emporter);
      expect(emporter.numTable, isNull);
    });

    test('lignes : quantité et prix unitaire', () {
      final c = ManagerModels.commande(_baseCommande());
      final l0 = c.lignes.first;
      expect(l0.produit, 'Poulet braisé');
      expect(l0.quantite, 2);
      expect(l0.prixUnitaire, 5000);
    });

    test('tableau de bord : CA encaissé et nb à encaisser', () {
      final tb = ManagerModels.tableauBord({
        'ca_encaisse': 250000,
        'nb_encaissees': 87,
        'nb_commandes': 90,
        'nb_en_cuisine': 2,
        'nb_annulees': 1,
        'montant_annule': 5000,
        'nb_a_encaisser': 3,
        'montant_a_encaisser': 18000,
        'par_activite': [],
        'par_mode': [],
        'par_serveuse': [],
      });
      expect(tb.caEncaisse, 250000);
      expect(tb.nbEncaissees, 87);
      expect(tb.nbAEncaisser, 3);
      expect(tb.montantAEncaisser, 18000);
    });

    test('tableau de bord vide : pas d\'exception', () {
      final tb = ManagerModels.tableauBord(const {});
      expect(tb.caEncaisse, 0);
      expect(tb.nbAEncaisser, 0);
    });

    test('ModePaiement.code aller-retour', () {
      for (final mode in ModePaiement.values) {
        final parsed = ModePaiement.values.firstWhere((m) => m.code == mode.code);
        expect(parsed, mode);
      }
    });
  });
}

// Tests unitaires : module annulation et période d'analyse
// Vérifie le parsing des commandes annulées et les calculs de PeriodeAnalyse.
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/features/manager/data/models/manager_models.dart';
import 'package:resto_manager/features/manager/domain/entities/analyses.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';

Map<String, dynamic> _commande({
  String statut = 'en_attente',
  String? motif,
  String? modePaiement,
}) =>
    {
      'id': 'cmd-x',
      'numero': 10,
      'type_commande': 'sur_place',
      'num_table': '1',
      'statut': statut,
      'created_at': '2026-09-29T12:00:00+00:00',
      'total_cfa': 7500,
      'mode_paiement': modePaiement,
      'encaisse_le': modePaiement != null ? '2026-09-29T12:30:00+00:00' : null,
      'motif_annulation': motif,
      'serveuse': 'Awa',
      'emetteur_role': 'serveuse',
      'lignes': [],
    };

void main() {
  group('Annulation — parsing et invariants', () {
    test('commande annulée : statut et motif', () {
      final c = ManagerModels.commande(
        _commande(statut: 'annulee', motif: 'Erreur de saisie'),
      );
      expect(c.statut, StatutCommande.annulee);
      expect(c.motifAnnulation, 'Erreur de saisie');
      expect(c.encaisseLe, isNull);
    });

    test('commande payée et annulée ultérieurement : encaisseLe conservé', () {
      // Cas edge : commande encaissée puis annulée (cas exceptionnel)
      final c = ManagerModels.commande(
        _commande(
          statut: 'annulee',
          motif: 'Remboursement demandé',
          modePaiement: 'espece',
        ),
      );
      expect(c.statut, StatutCommande.annulee);
      expect(c.motifAnnulation, 'Remboursement demandé');
      expect(c.encaisseLe, isNotNull);
    });

    test('commande sans motif : motifAnnulation null', () {
      final c = ManagerModels.commande(_commande(statut: 'en_attente'));
      expect(c.motifAnnulation, isNull);
    });

    test('tableau de bord : nbAnnulees et montantAnnule', () {
      final tb = ManagerModels.tableauBord({
        'ca_encaisse': 100000,
        'nb_encaissees': 20,
        'nb_commandes': 25,
        'nb_en_cuisine': 0,
        'nb_annulees': 3,
        'montant_annule': 15000,
        'nb_a_encaisser': 2,
        'montant_a_encaisser': 8000,
        'par_activite': [],
        'par_mode': [],
        'par_serveuse': [],
      });
      expect(tb.nbAnnulees, 3);
      expect(tb.montantAnnule, 15000);
    });
  });

  group('PeriodeAnalyse — calculs de périodes', () {
    final ref = DateTime(2026, 9, 29); // un lundi

    test('aujourd\'hui : debut = minuit, fin = demain minuit', () {
      final p = PeriodeAnalyse.pour(TypePeriode.aujourdhui, ref);
      expect(p.debut, DateTime(2026, 9, 29));
      expect(p.fin, DateTime(2026, 9, 30));
    });

    test('semaine courante : lundi → dimanche suivant', () {
      final p = PeriodeAnalyse.pour(TypePeriode.semaine, ref);
      // ref est un lundi → début de semaine = même jour
      expect(p.debut.weekday, DateTime.monday);
      expect(p.fin.difference(p.debut).inDays, 7);
    });

    test('mois courant : 1er du mois → 1er du mois suivant', () {
      final p = PeriodeAnalyse.pour(TypePeriode.mois, ref);
      expect(p.debut, DateTime(2026, 9, 1));
      expect(p.fin, DateTime(2026, 10, 1));
    });

    test('trimestre courant : début de trimestre → début du suivant', () {
      final p = PeriodeAnalyse.pour(TypePeriode.trimestre, ref);
      // Septembre = T3 (juillet-septembre)
      expect(p.debut, DateTime(2026, 7, 1));
      expect(p.fin, DateTime(2026, 10, 1));
    });

    test('personnalisée : borne fin = au + 1 jour', () {
      final du = DateTime(2026, 9, 1);
      final au = DateTime(2026, 9, 15);
      final p = PeriodeAnalyse.pour(TypePeriode.personnalisee, ref, du: du, au: au);
      expect(p.debut, du);
      expect(p.fin, DateTime(2026, 9, 16));
    });

    test('périodes sont cohérentes : debut < fin', () {
      for (final type in TypePeriode.values) {
        if (type == TypePeriode.personnalisee) continue;
        final p = PeriodeAnalyse.pour(type, ref);
        expect(p.debut.isBefore(p.fin), isTrue, reason: '${type.name}: $p');
      }
    });
  });

  group('Analyses — parsing des agrégats', () {
    test('analyses vides : totaux à 0', () {
      final a = ManagerModels.analyses(const {});
      expect(a.ca, 0);
      expect(a.nbCommandes, 0);
    });

    test('analyses avec données', () {
      final a = ManagerModels.analyses({
        'resume': {
          'ca': 320000,
          'encaisse': 300000,
          'nb_commandes': 120,
          'nb_annulees': 4,
          'montant_annule': 12000,
        },
        'produits': [],
        'personnel': [],
        'creneaux': [],
        'modes': [],
        'annulations': [],
        'zones': [],
      });
      expect(a.ca, 320000);
      expect(a.nbCommandes, 120);
      expect(a.nbAnnulees, 4);
    });
  });
}

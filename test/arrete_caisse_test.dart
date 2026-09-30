// Tests unitaires : module arrêté de caisse
// Vérifie le parsing des modèles et les calculs de synthèse de caisse.
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/features/manager/data/models/manager_models.dart';

Map<String, dynamic> _baseArrete({
  List<Map<String, dynamic>>? agents,
}) =>
    {
      'id': 'arrete-1',
      'debut': '2026-09-29T00:00:00Z',
      'fin': '2026-09-29T22:00:00Z',
      'cloture_par': 'Fatou Manager',
      'nb_encaissements': 50,
      'total_encaisse': 150000,
      'total_especes': 130000,
      'total_mobile_money': 20000,
      'total_carte': 0,
      'total_reel_especes': 128000,
      'ecart_total': -2000,
      'nb_non_encaissees': 2,
      'montant_non_encaisse': 8000,
      'agents': agents ??
          [
            {
              'agent_id': 'a1',
              'nom': 'Awa Serveuse',
              'role': 'serveuse',
              'nb': 30,
              'especes': 90000,
              'mobile_money': 20000,
              'carte': 0,
              'total': 110000,
              'reel': 88000,
              'ecart': -2000,
            },
            {
              'agent_id': 'a2',
              'nom': 'Seydou Brochettier',
              'role': 'brochettier',
              'nb': 20,
              'especes': 40000,
              'mobile_money': 0,
              'carte': 0,
              'total': 40000,
              'reel': 40000,
              'ecart': 0,
            },
          ],
    };

void main() {
  group('ArreteCaisse — parsing', () {
    test('arrêté avec 2 agents : champs parsés correctement', () {
      final a = ManagerModels.arrete(_baseArrete());
      expect(a.totalEncaisse, 150000);
      expect(a.totalEspeces, 130000);
      expect(a.totalMobileMoney, 20000);
      expect(a.ecartTotal, -2000);
      expect(a.cloturePar, 'Fatou Manager');
      expect(a.agents.length, 2);
    });

    test('agents : espèces + mobile money + total + ecart', () {
      final a = ManagerModels.arrete(_baseArrete());
      final awa = a.agents.first;
      expect(awa.nom, 'Awa Serveuse');
      expect(awa.especes, 90000);
      expect(awa.mobileMoney, 20000);
      expect(awa.total, 110000);
      expect(awa.ecart, -2000);
    });

    test('total espèces = somme des espèces des agents', () {
      final a = ManagerModels.arrete(_baseArrete());
      final somme = a.agents.fold<int>(0, (s, ag) => s + ag.especes);
      expect(somme, 130000);
    });

    test('arrêté sans agents : liste vide, pas d\'exception', () {
      final a = ManagerModels.arrete(_baseArrete(agents: []));
      expect(a.agents, isEmpty);
      expect(a.totalEncaisse, 150000);
    });

    test('non encaissées : nb et montant', () {
      final a = ManagerModels.arrete(_baseArrete());
      expect(a.nbNonEncaissees, 2);
      expect(a.montantNonEncaisse, 8000);
    });
  });

  group('ArreteEnCours — parsing', () {
    test('données complètes avec agents et non-encaissées', () {
      final enc = ManagerModels.arreteEnCours({
        'debut': '2026-09-29T00:00:00Z',
        'fin': '2026-09-29T22:00:00Z',
        'agents': [
          {
            'agent_id': 'a1',
            'nom': 'Awa Serveuse',
            'role': 'serveuse',
            'nb': 20,
            'especes': 50000,
            'mobile_money': 10000,
            'carte': 0,
            'total': 60000,
          },
        ],
        'non_encaissees': [
          {'nom': 'Awa Serveuse', 'nb': 2, 'montant': 12000},
        ],
      });
      expect(enc.agents.length, 1);
      expect(enc.agents.first.total, 60000);
      expect(enc.nonEncaissees.length, 1);
      expect(enc.nonEncaissees.first.montant, 12000);
    });

    test('arrêté vide : aucune exception', () {
      final enc = ManagerModels.arreteEnCours({
        'debut': '2026-09-29T00:00:00Z',
        'fin': '2026-09-29T22:00:00Z',
      });
      expect(enc.agents, isEmpty);
      expect(enc.nonEncaissees, isEmpty);
    });
  });

  group('SessionCaisse — parsing', () {
    Map<String, dynamic> baseSession({String statut = 'ouverte', String? heureFermeture}) => {
          'id': 'sess-1',
          'serveuse': 'Awa Serveuse',
          'manager': null,
          'statut': statut,
          'heure_ouverture': '2026-09-29T08:00:00Z',
          'heure_fermeture': heureFermeture,
          'nb_commandes': 5,
          'total_ventes': 30000,
          'total_encaisse': 25000,
          'especes': 15000,
          'mobile_money': 10000,
          'carte': 0,
          'nb_non_encaissees': 1,
          'montant_non_encaisse': 5000,
          'total_theorique': 25000,
          'total_reel': heureFermeture != null ? 24000 : null,
          'ecart': heureFermeture != null ? -1000 : null,
        };

    test('session ouverte : fermeeLe null, totalEncaisse renseigné', () {
      final s = ManagerModels.session(baseSession());
      expect(s.fermeeLe, isNull);
      expect(s.totalEncaisse, 25000);
      expect(s.ouverte, isTrue);
    });

    test('session fermée : fermeeLe renseigné, ouverte false', () {
      final s = ManagerModels.session(baseSession(
        statut: 'fermee',
        heureFermeture: '2026-09-29T22:00:00Z',
      ));
      expect(s.fermeeLe, isNotNull);
      expect(s.ouverte, isFalse);
      expect(s.ecart, -1000);
    });
  });
}

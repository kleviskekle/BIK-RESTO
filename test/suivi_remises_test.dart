import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:resto_manager/features/manager/domain/entities/suivi_remises.dart';
import 'package:resto_manager/features/manager/presentation/controllers/manager_providers.dart';
import 'package:resto_manager/features/manager/presentation/controllers/suivi_remises_providers.dart';
import 'package:resto_manager/features/manager/presentation/widgets/vue_suivi_remises.dart';

// Réponse de suivi_remises_caisse (migration 085) sur un Postgres de test.
final _json = <String, dynamic>{
  'jour': '2026-12-19',
  'debut': '2026-12-19T06:00:00+00:00',
  'fin': '2026-12-20T06:00:00+00:00',
  'anciennes': [
    {
      'etat': 'non_envoyee', 'total': 4500, 'numero': 7, 'agent_nom': 'Catherine Kossi',
      'demande_le': null, 'commande_id': 'c7', 'encaisse_le': '2026-12-06T22:53:00+00:00',
      'mode_paiement': 'espece',
    },
  ],
  'serveuses': [
    {
      'nb': 3, 'nom': 'Catherine Kossi', 'role': 'serveuse', 'total': 6500, 'especes': 6500,
      'refusee': 0, 'validee': 3000, 'agent_id': 's1', 'a_remettre': 3500, 'en_attente': 1500,
      'nb_refusee': 0, 'non_envoyee': 2000, 'nb_en_attente': 1, 'nb_non_envoyee': 1,
      'commandes': [
        {
          'etat': 'en_attente', 'total': 1500, 'numero': 2, 'agent_nom': 'Catherine Kossi',
          'demande_le': '2026-12-19T20:01:00+00:00', 'commande_id': 'c2',
          'encaisse_le': '2026-12-19T20:00:00+00:00', 'mode_paiement': 'espece',
        },
        {
          'etat': 'non_envoyee', 'total': 2000, 'numero': 3, 'agent_nom': 'Catherine Kossi',
          'demande_le': null, 'commande_id': 'c3',
          'encaisse_le': '2026-12-20T01:30:00+00:00', 'mode_paiement': 'espece',
        },
      ],
    },
    {
      'nb': 2, 'nom': 'Evelyne Egah', 'role': 'serveuse', 'total': 2500, 'especes': 2500,
      'refusee': 0, 'validee': 2500, 'agent_id': 's2', 'a_remettre': 0, 'en_attente': 0,
      'nb_refusee': 0, 'non_envoyee': 0, 'nb_en_attente': 0, 'nb_non_envoyee': 0, 'commandes': [],
    },
  ],
  'ventes_manager': {'nb': 1, 'total': 7000, 'especes': 7000},
};

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  test('suivi_remises_caisse : totaux par serveuse et de la journée', () {
    final s = SuiviRemises.depuisJson(_json);
    expect(s.jour, DateTime(2026, 12, 19));
    expect(s.attendu, 9000);
    expect(s.recu, 5500);
    expect(s.aRemettre, 3500);
    expect(s.totalAnciennes, 4500);
    expect(s.nbVentesManager, 1);
    expect(s.totalVentesManager, 7000);
    final c = s.serveuses.first;
    expect(c.aJour, isFalse);
    expect(c.commandes.map((x) => x.etat), [EtatRemise.enAttente, EtatRemise.nonEnvoyee]);
    expect(c.commandes.last.demandeLe, isNull);
    expect(s.serveuses.last.aJour, isTrue);
    expect(s.anciennes.single.etat, EtatRemise.nonEnvoyee);
  });

  testWidgets('écran « Ce soir » : reste à récupérer et commandes à traiter', (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        suiviRemisesProvider.overrideWith((ref) async => SuiviRemises.depuisJson(_json)),
        commandesManagerProvider.overrideWith((ref) async => const []),
      ],
      child: const MaterialApp(home: Scaffold(body: VueSuiviRemises())),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Ce soir'), findsOneWidget);
    expect(find.textContaining('Reste à récupérer'), findsOneWidget);
    expect(find.textContaining('Doit'), findsOneWidget);
    expect(find.text('Tout reçu'), findsOneWidget);
    expect(find.textContaining('1 commande(s) jamais reçue(s)'), findsOneWidget);
    // Les deux commandes de Catherine : une à refuser ou recevoir, une à recevoir.
    expect(find.text('Refuser'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Reçu'), findsNWidgets(2));
    expect(find.textContaining('Pas de remise à faire'), findsOneWidget);
  });
}

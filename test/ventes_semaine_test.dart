import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/theme/app_theme.dart';
import 'package:resto_manager/features/manager/domain/entities/ventes_semaine.dart';
import 'package:resto_manager/features/manager/presentation/controllers/ventes_semaine_providers.dart';
import 'package:resto_manager/features/manager/presentation/widgets/graphique_semaine.dart';

final _json = {
  'debut': '2026-12-21',
  'aujourdhui': '2026-12-23',
  'jours': [
    for (var i = 0; i < 7; i++)
      {
        'jour': '2026-12-${21 + i}',
        'ca_encaisse': i <= 2 ? 50000 + i * 10000 : 0,
        'nb_encaissees': i <= 2 ? 20 + i : 0,
        'ca_semaine_precedente': 80000 + i * 5000,
        'nb_semaine_precedente': 30 + i,
      },
  ],
};

void main() {
  test('ventes de la semaine : lecture, jour en cours, échelle et totaux', () {
    final s = VentesSemaine.depuisJson(_json);
    expect(s.jours, hasLength(7));
    expect(s.indexAujourdhui, 2);
    expect(s.caMax, 110000);
    expect(s.totalCa, 50000 + 60000 + 70000);
    expect(s.totalCommandes, 20 + 21 + 22);
    expect(s.jours.first.caSemainePrecedente, 80000);
  });

  test('montant court du graphique', () {
    expect(montantCourt(0), '0');
    expect(montantCourt(800), '800');
    expect(montantCourt(81800), '81,8k');
    expect(montantCourt(81000), '81k');
    expect(montantCourt(1250000), '1,25M');
  });

  testWidgets('graphique de la semaine : 7 jours, détail du jour, pas de débordement', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ventesSemaineProvider.overrideWith((ref) async => VentesSemaine.depuisJson(_json)),
      ],
      child: MaterialApp(
        theme: AppTheme.sombre(),
        home: const Scaffold(
          body: Center(child: SizedBox(width: 140, child: GraphiqueSemaine())),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('L'), findsOneWidget);
    expect(find.text('D'), findsOneWidget);
    expect(find.textContaining('Mercredi : 70 000 FCFA · 22 cmd'), findsOneWidget);

    await tester.tap(find.text('L'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Lundi : 50 000 FCFA · 20 cmd'), findsOneWidget);
    expect(find.textContaining('Sem. dernière : 80k · 30 cmd'), findsOneWidget);

    await tester.tap(find.text('D'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dimanche : à venir'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

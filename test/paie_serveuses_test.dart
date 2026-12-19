import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:resto_manager/features/manager/data/repositories/paie_serveuses_repository.dart';
import 'package:resto_manager/features/manager/domain/entities/paie_serveuses.dart';
import 'package:resto_manager/features/manager/presentation/controllers/paie_serveuses_providers.dart';
import 'package:resto_manager/features/manager/presentation/widgets/vue_paie_serveuses.dart';

// Réponse de paie_serveuses('2026-12-19') sur la base de test locale (083).
Map<String, dynamic> _reponse({int solde = 750}) => {
      'semaine': {'debut': '2026-12-14', 'fin': '2026-12-20', 'en_cours': true},
      'totaux': {
        'du_semaine_cfa': 440,
        'remis_semaine_cfa': 0,
        'reste_fin_semaine_cfa': solde,
        'reste_a_payer_cfa': solde,
      },
      'serveuses': [
        {
          'id': 's1',
          'nom': 'Ama K',
          'actif': true,
          'produits': 18,
          'pourboires_cfa': 270,
          'commissions_cfa': 120,
          'nb_commissions': 1,
          'ajustements_cfa': 50,
          'du_semaine_cfa': 440,
          'remis_pourboire_cfa': 0,
          'remis_commission_cfa': 0,
          'remis_semaine_cfa': 0,
          'reste_fin_semaine_cfa': solde,
          'solde_pourboire_cfa': solde == 0 ? 0 : 430,
          'solde_commission_cfa': solde == 0 ? 0 : 320,
          'reste_a_payer_cfa': solde,
          'dernier_paiement_le': '2026-12-13T23:00:00Z',
        },
      ],
      'historique': [
        {'debut': '2026-12-14', 'du_cfa': 440, 'remis_cfa': 0},
        {'debut': '2026-12-07', 'du_cfa': 410, 'remis_cfa': 100},
      ],
    };

class _Repo implements PaieServeusesRepository {
  final appels = <String?>[];
  final paiements = <(String, int, int)>[];
  bool paye = false;

  @override
  Future<PaieServeuses> lire({String? jour}) async {
    appels.add(jour);
    return PaieServeuses.depuisJson(_reponse(solde: paye ? 0 : 750));
  }

  @override
  Future<SoldesPaie> payer({required String utilisateurId, required int pourboire, required int commission}) async {
    paiements.add((utilisateurId, pourboire, commission));
    paye = true;
    return const SoldesPaie(pourboireFcfa: 0, commissionFcfa: 0, resteFcfa: 0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  test('paie_serveuses : semaine, totaux, détail et historique', () {
    final p = PaieServeuses.depuisJson(_reponse());
    expect(p.debut, DateTime(2026, 12, 14));
    expect(p.fin, DateTime(2026, 12, 20));
    expect(p.enCours, isTrue);
    expect(p.duSemaineFcfa, 440);
    expect(p.resteAPayerFcfa, 750);
    final s = p.serveuses.single;
    expect(s.pourboiresFcfa + s.commissionsFcfa + s.ajustementsFcfa, s.duSemaineFcfa);
    expect(s.soldePourboireFcfa + s.soldeCommissionFcfa, s.resteAPayerFcfa);
    expect(s.aPayer, isTrue);
    expect(s.dernierPaiementLe, isNotNull);
    expect(p.historique.length, 2);
    expect(p.historique.last.remisFcfa, 100);
  });

  test('soldes vides : rien à payer', () {
    final s = PaieServeuse.depuisJson({'id': 'x'});
    expect(s.aPayer, isFalse);
    expect(s.nom, '');
    expect(s.actif, isTrue);
  });

  testWidgets('Payer remet pourboire et commissions, puis recharge', (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _Repo();
    await tester.pumpWidget(ProviderScope(
      overrides: [paieServeusesRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(home: Scaffold(body: VuePaieServeuses())),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Semaine du 14 déc.'), findsOneWidget);
    expect(find.text('Semaine en cours'), findsOneWidget);
    expect(find.textContaining('Commissions Top'), findsWidgets);
    expect(repo.appels, [null]);

    await tester.tap(find.widgetWithText(FilledButton, 'Payer'));
    await tester.pumpAndSettle();
    expect(find.text('Payer Ama K'), findsOneWidget);
    await tester.tap(find.text('Confirmer la remise'));
    await tester.pumpAndSettle();

    expect(repo.paiements, [('s1', 430, 320)]);
    expect(repo.appels.length, 2);
    final bouton = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Payer'));
    expect(bouton.onPressed, isNull);

    // Semaine précédente
    await tester.tap(find.byTooltip('Semaine précédente'));
    await tester.pumpAndSettle();
    expect(repo.appels.last, '2026-12-07');
  });
}

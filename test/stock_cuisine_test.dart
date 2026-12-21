import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/notifications/alertes_sonores.dart';
import 'package:resto_manager/core/theme/app_theme.dart';
import 'package:resto_manager/features/stock_cuisine/data/stock_cuisine_repository.dart';
import 'package:resto_manager/features/stock_cuisine/domain/stock_cuisine.dart';
import 'package:resto_manager/features/stock_cuisine/presentation/controle_stock_cuisine.dart';
import 'package:resto_manager/features/stock_cuisine/presentation/stock_cuisine_providers.dart';

Map<String, dynamic> _ingredient(String id, String nom,
        {int? releve,
        int? reste,
        int moyen = 8,
        int max = 11,
        String statut = 'inconnu',
        String? raison,
        String mode = 'quantite',
        String? niveau}) =>
    {
      'id': id,
      'nom': nom,
      'unite': 'pains',
      'mode': mode,
      'niveau': niveau,
      'produits': ['🌯 SHAWARMA', '🌯 SHAWARMA POULET'],
      'dernier_releve': releve,
      'releve_le': releve == null && niveau == null ? null : '2026-12-21T19:02:00+00:00',
      'releve_par': releve == null && niveau == null ? null : 'Ama',
      'consomme_depuis': releve == null ? 0 : releve - (reste ?? releve),
      'reste_estime': reste,
      'besoin_moyen': moyen,
      'besoin_max': max,
      'jours_compares': 4,
      'manque': reste == null ? null : (moyen - reste).clamp(0, 999),
      'statut': statut,
      'raison': raison,
    };

Map<String, dynamic> _etat(List<Map<String, dynamic>> ingredients) => {
      'creneau': '19:00',
      'prochain_creneau': '20:00',
      'fin_service': '23:59',
      'a_controler': ingredients.any((i) => i['raison'] != null),
      'ingredients': ingredients,
    };

class _Repo implements StockCuisineRepository {
  _Repo(this.avant, this.apres);

  EtatStockCuisine avant;
  final EtatStockCuisine apres;
  Map<String, Object>? recu;

  @override
  Future<EtatStockCuisine> etat({String? restaurantId}) async => avant;

  @override
  Future<EtatStockCuisine> declarer(Map<String, Object> releves, {String? restaurantId}) async {
    recu = releves;
    avant = apres;
    return apres;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sons implements AlertesSonores {
  final enBoucle = <Object>{};
  @override
  Future<void> bip() async {}
  @override
  Future<void> sonnerie() async {}
  @override
  Future<void> vibrer() async {}
  @override
  Future<void> demarrerAlerteContinue(Object source, SonAlerte son) async => enBoucle.add(source);
  @override
  Future<void> arreterAlerte(Object source) async => enBoucle.remove(source);
  @override
  void notifier({required String titre, String? corps}) {}
  @override
  Future<void> demanderPermissionNotifications() async {}
}

/// Écran cuisine minimal : même enchaînement que KdsPage.
class _Cuisine extends ConsumerWidget {
  const _Cuisine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(etatStockCuisineProvider(null)).valueOrNull;
    final resultat = ref.watch(resultatStockProvider);
    if (resultat != null) return Scaffold(body: ResultatStockCuisine(etat: resultat));
    if (comptageAFaire(etat, ref.watch(reportStockJusquaProvider), DateTime.now())) {
      return Scaffold(body: ControleStockCuisine(etat: etat!));
    }
    return const Scaffold(body: Text('Écran des commandes'));
  }
}

void main() {
  test('lecture de l’état, textes du verdict et du besoin', () {
    final e = EtatStockCuisine.depuisJson(_etat([
      _ingredient('p', 'Pain shawarma', releve: 13, reste: 5, statut: 'manque', raison: 'bas'),
      _ingredient('m', 'Mayonnaise', releve: 30, reste: 30, statut: 'ok'),
      _ingredient('v', 'Viande', raison: 'heure'),
    ]));
    expect(e.aControler, isTrue);
    expect(e.aRelever.map((i) => i.nom), ['Pain shawarma', 'Viande']);
    expect(e.enAlerte.map((i) => i.nom), ['Pain shawarma']);
    expect(e.titreRappel, 'Contrôle des stocks de 19:00');
    final pain = e.ingredients.first;
    expect(pain.statut, StatutStock.manque);
    expect(pain.manque, 3);
    expect(pain.texteVerdict, 'Ça ne tiendra pas : il manque environ 3 pains');
    expect(pain.texteBesoin, 'Il faut environ 8 pains d’ici la fin (jusqu’à 11 les grosses soirées)');
    expect(pain.relevePar, 'Ama');
    expect(e.ingredients[2].statut, StatutStock.inconnu);
    expect(pain.titre, 'Pain shawarma : reste environ 5 pains');
    expect(pain.court, 'Pain shawarma : 5');
  });

  test('mode niveau : Très suffisant / Suffisant / Pas assez', () {
    final e = EtatStockCuisine.depuisJson(_etat([
      _ingredient('v', 'Viande', mode: 'niveau', niveau: 'pas_assez', statut: 'manque'),
      _ingredient('m', 'Mayonnaise', mode: 'niveau', niveau: 'suffisant', statut: 'juste'),
      _ingredient('h', 'Huile', mode: 'niveau', raison: 'heure'),
    ]));
    final viande = e.ingredients.first;
    expect(viande.parNiveau, isTrue);
    expect(viande.niveau, NiveauStock.pasAssez);
    expect(viande.texteVerdict, 'Pas assez : le gérant et l’admin sont prévenus');
    expect(viande.texteBesoin, isEmpty);
    expect(viande.titre, 'Viande : Pas assez');
    expect(e.ingredients[1].court, 'Mayonnaise : Suffisant');
    expect(e.ingredients[2].titre, 'Huile : pas vérifié');
    expect(motStatut(viande), 'Pas assez');
  });

  test('heures de contrôle saisies', () {
    expect(heureNormalisee('19:00'), '19:00');
    expect(heureNormalisee('9:30'), '09:30');
    expect(heureNormalisee('22h30'), '22:30');
    expect(heureNormalisee('20h'), '20:00');
    expect(heureNormalisee('24:00'), isNull);
    expect(heureNormalisee('abc'), isNull);
  });

  test('rappel repoussé de 5 min', () {
    final e = EtatStockCuisine.depuisJson(_etat([_ingredient('p', 'Pain', raison: 'heure')]));
    final maintenant = DateTime(2026, 12, 21, 19, 1);
    expect(comptageAFaire(e, null, maintenant), isTrue);
    expect(comptageAFaire(e, maintenant.add(const Duration(minutes: 5)), maintenant), isFalse);
    expect(comptageAFaire(e, maintenant.subtract(const Duration(seconds: 1)), maintenant), isTrue);
    expect(comptageAFaire(null, null, maintenant), isFalse);
  });

  test('ingrédients proposés à partir des plats', () {
    const produits = [
      ProduitCuisine(id: '1', nom: '🌯 SHAWARMA'),
      ProduitCuisine(id: '2', nom: 'Chawarma poulet'),
      ProduitCuisine(id: '3', nom: '🍔 DOUBLE BURGER'),
      ProduitCuisine(id: '4', nom: '🥗 SALADE DE CHOUX'),
      ProduitCuisine(id: '5', nom: '🍝 SPAGHETTI ROUGE'),
      ProduitCuisine(id: '6', nom: '🍟 FRITE VIANDE'),
    ];
    final p = {for (final i in propositionsDeBase(produits)) i.nom: i.produits.map((x) => x.produitId).toList()};
    expect(p.keys, ['Pain shawarma', 'Pain burger', 'Viande', 'Mayonnaise', 'Chou', 'Huile']);
    final modes = {for (final i in propositionsDeBase(produits)) i.nom: i.mode};
    expect(modes['Pain shawarma'], ModeComptage.quantite);
    expect(modes['Pain burger'], ModeComptage.quantite);
    expect(modes['Viande'], ModeComptage.niveau);
    expect(modes['Mayonnaise'], ModeComptage.niveau);
    expect(modes['Chou'], ModeComptage.niveau);
    expect(modes['Huile'], ModeComptage.niveau);
    expect(p['Huile'], ['2', '6']); // Chawarma poulet, FRITE VIANDE
    expect(p['Pain shawarma'], ['1', '2']);
    expect(p['Pain burger'], ['3']);
    expect(p['Viande'], ['1', '2', '3', '6']);
    expect(p['Chou'], ['1', '2', '3', '4']);
    // Déjà suivis : pas proposés deux fois.
    final reste = propositionsDeBase(produits, existants: const [IngredientConfig(nom: 'pain shawarma')]);
    expect(reste.map((i) => i.nom), isNot(contains('Pain shawarma')));
  });

  testWidgets('cuisine : sonne, nombre de pains + niveau de viande, verdict, retour', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final avant = EtatStockCuisine.depuisJson(_etat([
      _ingredient('p', 'Pain shawarma', raison: 'heure'),
      _ingredient('v', 'Viande', mode: 'niveau', raison: 'heure'),
    ]));
    final apres = EtatStockCuisine.depuisJson(_etat([
      _ingredient('p', 'Pain shawarma', releve: 6, reste: 6, statut: 'manque'),
      _ingredient('v', 'Viande', mode: 'niveau', niveau: 'pas_assez', statut: 'manque'),
    ]));
    final repo = _Repo(avant, apres);
    final sons = _Sons();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        stockCuisineRepositoryProvider.overrideWithValue(repo),
        alertesSonoresProvider.overrideWithValue(sons),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const _Cuisine()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Contrôle des stocks de 19:00'), findsOneWidget);
    expect(sons.enBoucle, isNotEmpty); // ça sonne
    expect(find.text('Encore 2 à remplir'), findsOneWidget);

    // Pains : + jusqu'à 5, puis saisie directe 6.
    for (var k = 0; k < 5; k++) {
      await tester.tap(find.byKey(const ValueKey('stock-plus-p')));
    }
    await tester.pump();
    expect(find.text('5'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('stock-champ-p')), '6');
    await tester.pump();
    expect(find.text('Encore 1 à remplir'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stock-valider')));
    await tester.pump();
    expect(repo.recu, isNull); // bouton inactif tant qu'il manque une réponse

    await tester.tap(find.byKey(const ValueKey('stock-niveau-v-pas_assez')));
    await tester.pump();
    expect(find.text('VALIDER'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stock-valider')));
    await tester.pumpAndSettle();
    expect(repo.recu, {'p': 6, 'v': NiveauStock.pasAssez});
    expect(sons.enBoucle, isEmpty); // la sonnerie s'arrête
    expect(find.text('À racheter : Pain shawarma, Viande'), findsOneWidget);
    expect(find.text('Manque 2'), findsOneWidget);
    expect(find.text('Pas assez'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('stock-retour')));
    await tester.pumpAndSettle();
    expect(find.text('Écran des commandes'), findsOneWidget);
  });

  testWidgets('cuisine : « Rappeler dans 5 min » coupe la sonnerie', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final avant = EtatStockCuisine.depuisJson(_etat([_ingredient('p', 'Pain shawarma', raison: 'commandes')]));
    final sons = _Sons();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        stockCuisineRepositoryProvider.overrideWithValue(_Repo(avant, avant)),
        alertesSonoresProvider.overrideWithValue(sons),
      ],
      child: MaterialApp(theme: AppTheme.clair(), home: const _Cuisine()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Beaucoup de commandes : recomptez'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stock-reporter')));
    await tester.pumpAndSettle();
    expect(find.text('Écran des commandes'), findsOneWidget);
    expect(sons.enBoucle, isEmpty);
  });
}

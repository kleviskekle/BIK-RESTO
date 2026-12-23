import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/notifications/alertes_sonores.dart';
import 'package:resto_manager/core/theme/app_theme.dart';
import 'package:resto_manager/features/mise_en_place/data/mise_en_place_repository.dart';
import 'package:resto_manager/features/mise_en_place/domain/mise_en_place.dart';
import 'package:resto_manager/features/mise_en_place/presentation/alerte_mise_en_place.dart';
import 'package:resto_manager/features/mise_en_place/presentation/mise_en_place_providers.dart';
import 'package:resto_manager/features/mise_en_place/presentation/suivi_mise_en_place.dart';
import 'package:resto_manager/features/mise_en_place/presentation/vue_mise_en_place.dart';

Map<String, dynamic> _prep({
  String raison = 'a_lancer',
  int? proposition = 4,
  Map<String, dynamic>? lot,
  int restants = 0,
  int aRetirer = 0,
  double rythme = 1.3,
  int? attente,
  bool enRetard = false,
  int servis = 0,
  int lots = -1,
  int retires = 0,
}) =>
    {
      'id': 'p1',
      'nom': 'Shawarma',
      'actif': true,
      'produits': ['🌯 SHAWARMA', '🍟 FRITE ALLOCO SHAWARMA'],
      'conservation_min': 90,
      'horizon_min': 45,
      'lot': lot,
      'restants': restants,
      'a_retirer': aRetirer,
      'proposition': proposition == null ? null : {'quantite': proposition, 'cible': proposition + restants},
      'raison': raison,
      'attente_min': attente,
      'rappel_min': 10,
      'en_retard': enRetard,
      'prevision': {
        'attendus': 5.2,
        'habituel': 4,
        'rythme': rythme,
        'vendus_aujourdhui': 7,
        'habituel_a_cette_heure': 5,
        'jours_compares': 13,
        'memes_jours_compares': 4,
      },
      'aujourdhui': {
        'lots': lots >= 0 ? lots : (lot == null ? 0 : 1),
        'prepares': lot == null ? 0 : 4,
        'retires': retires,
        'servis_davance': servis,
      },
    };

Map<String, dynamic> _lot({int quantite = 4, int vendus = 0, int restants = 4, int age = 3, int report = 0}) => {
      'id': 'l1',
      'quantite': quantite,
      'report': report,
      'retires': 0,
      'vendus': vendus,
      'restants': restants,
      'lance_le': '2026-12-23T19:02:00+00:00',
      'lance_par': 'Koffi',
      'age_min': age,
      'age_plus_ancien_min': age,
    };

EtatMiseEnPlace _etat(Map<String, dynamic> p) => EtatMiseEnPlace.depuisJson({
      'restaurant_id': 'r1',
      'preparations': [p],
    });

class _Repo implements MiseEnPlaceRepository {
  _Repo(this.courant, {this.apresLancer, this.apresRetrait});

  EtatMiseEnPlace courant;
  final EtatMiseEnPlace? apresLancer;
  final EtatMiseEnPlace? apresRetrait;
  (String, int)? lance;
  (String, int)? retire;
  PreparationConfig? enregistre;
  ConfigMiseEnPlace? configuration;

  @override
  Future<EtatMiseEnPlace> etat({String? restaurantId}) async => courant;

  @override
  Future<EtatMiseEnPlace> lancer(String preparationId, int quantite, {String? restaurantId}) async {
    lance = (preparationId, quantite);
    return courant = apresLancer ?? courant;
  }

  @override
  Future<EtatMiseEnPlace> retirer(String preparationId, int nombre, {String? restaurantId}) async {
    retire = (preparationId, nombre);
    return courant = apresRetrait ?? courant;
  }

  @override
  Future<ConfigMiseEnPlace> config({String? restaurantId}) async => configuration!;

  @override
  Future<void> enregistrer(PreparationConfig p, {String? restaurantId}) async => enregistre = p;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sons implements AlertesSonores {
  final enBoucle = <Object>{};
  final notifications = <String>[];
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
  void notifier({required String titre, String? corps}) => notifications.add(titre);
  @override
  Future<void> demanderPermissionNotifications() async {}
}

/// Écran cuisine minimal : même enchaînement que KdsPage.
class _Cuisine extends ConsumerWidget {
  const _Cuisine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(etatMiseEnPlaceProvider(null)).valueOrNull;
    if (miseEnPlaceAFaire(etat, ref.watch(reportMiseEnPlaceJusquaProvider), DateTime.now())) {
      final p = etat!.aTraiter.first;
      return Scaffold(body: AlerteMiseEnPlace(key: ValueKey(p.cleAction), preparation: p));
    }
    return Scaffold(
      body: Column(children: [
        for (final p in etat?.preparations ?? const <EtatPreparation>[]) BandeauMiseEnPlace(preparation: p),
        const Text('Écran des commandes'),
      ]),
    );
  }
}

Future<void> _ouvrir(WidgetTester tester, _Repo repo, _Sons sons, Widget page) async {
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      miseEnPlaceRepositoryProvider.overrideWithValue(repo),
      alertesSonoresProvider.overrideWithValue(sons),
    ],
    child: MaterialApp(theme: AppTheme.sombre(), home: page),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('lecture de l’état et textes', () {
    final e = _etat(_prep());
    final p = e.preparations.single;
    expect(p.aLancer, isTrue);
    expect(p.titreAction, 'Démarrez 4 shawarmas');
    expect(p.prevision.texteRythme, 'journée plus forte que d’habitude');
    expect(texteAttendus(p), 'Environ 5 attendus dans les 45 prochaines minutes (journée plus forte que d’habitude)');
    expect(e.demandeAction, isTrue);
    expect(quantiteDe('Shawarma', 1), '1 shawarma');
    expect(quantiteDe('Shawarma', 3), '3 shawarmas');
    expect(texteDecompte(LotMiseEnPlace.depuisJson(_lot(quantite: 3, report: 1, vendus: 2, restants: 2))), '2 vendus sur 4 du lot');
    expect(texteDecompte(LotMiseEnPlace.depuisJson(_lot(quantite: 1, report: 1, vendus: 0, restants: 2))), '0 vendu sur 2 du lot');

    final retrait = _etat(_prep(raison: 'a_retirer', proposition: null, aRetirer: 2, restants: 2, lot: _lot(age: 95)));
    expect(retrait.preparations.single.titreAction, '2 shawarmas à retirer');
    expect(retrait.aTraiter.single.doitRetirer, isTrue);

    final calme = _etat(_prep(raison: 'creux', proposition: null, rythme: 0.7));
    expect(calme.demandeAction, isFalse);
    expect(calme.preparations.single.raison.explication, 'Heure calme : préparez à la commande');
    expect(calme.preparations.single.prevision.texteRythme, 'journée plus calme que d’habitude');

    // « Plus tard » : rien avant l'heure, puis à nouveau.
    final maintenant = DateTime(2026, 12, 23, 19);
    expect(miseEnPlaceAFaire(e, maintenant.add(const Duration(minutes: 5)), maintenant), isFalse);
    expect(miseEnPlaceAFaire(e, maintenant.subtract(const Duration(minutes: 1)), maintenant), isTrue);
  });

  testWidgets('cuisine : plein écran qui sonne, +1, lancement, puis décompte dans le bandeau', (tester) async {
    final repo = _Repo(
      _etat(_prep()),
      apresLancer: _etat(_prep(raison: 'en_cours', proposition: null, restants: 5, lot: _lot(quantite: 5, restants: 5))),
    );
    final sons = _Sons();
    await _ouvrir(tester, repo, sons, const _Cuisine());

    expect(find.text('DÉMARREZ'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('shawarmas'), findsOneWidget);
    expect(sons.enBoucle, isNotEmpty);
    expect(sons.notifications.single, '🌯 Démarrez 4 shawarmas');

    await tester.tap(find.byKey(const ValueKey('mep-plus')));
    await tester.pump();
    expect(find.text('C’est parti : je prépare 5'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mep-confirmer')));
    await tester.pumpAndSettle();

    expect(repo.lance, ('p1', 5));
    expect(sons.enBoucle, isEmpty);
    expect(find.text('Écran des commandes'), findsOneWidget);
    expect(find.text('Shawarma : 5 prêts à toaster'), findsOneWidget);
    expect(find.text('0 vendu sur 5 du lot'), findsOneWidget);
  });

  testWidgets('cuisine : shawarmas trop anciens à retirer', (tester) async {
    final repo = _Repo(
      _etat(_prep(raison: 'a_retirer', proposition: null, aRetirer: 2, restants: 2, lot: _lot(vendus: 2, restants: 2, age: 95))),
      apresRetrait: _etat(_prep(raison: 'creux', proposition: null, lot: _lot(vendus: 2, restants: 0, age: 95))),
    );
    final sons = _Sons();
    await _ouvrir(tester, repo, sons, const _Cuisine());

    expect(find.text('À RETIRER'), findsOneWidget);
    expect(find.text('Le plus ancien attend depuis 95 min.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mep-confirmer')));
    await tester.pumpAndSettle();
    expect(repo.retire, ('p1', 2));
    expect(find.text('Shawarma : aucun d’avance'), findsOneWidget);
    expect(find.textContaining('Heure calme'), findsOneWidget);
  });

  testWidgets('cuisine : « Plus tard » coupe la sonnerie et rend l’écran des commandes', (tester) async {
    final sons = _Sons();
    await _ouvrir(tester, _Repo(_etat(_prep())), sons, const _Cuisine());
    expect(find.text('Plus tard (5 min)'), findsOneWidget);
    expect(reportMiseEnPlace, const Duration(minutes: 5));
    await tester.tap(find.byKey(const ValueKey('mep-reporter')));
    await tester.pumpAndSettle();
    expect(find.text('Écran des commandes'), findsOneWidget);
    expect(sons.enBoucle, isEmpty);
  });

  testWidgets('gérant : état du moment, réglages et plats, enregistrement', (tester) async {
    final etat = _prep(raison: 'en_cours', proposition: null, restants: 3, lot: _lot(vendus: 1, restants: 3));
    final repo = _Repo(_etat(etat))
      ..configuration = ConfigMiseEnPlace.depuisJson({
        'restaurant_id': 'r1',
        'preparations': [
          {
            'id': 'p1',
            'nom': 'Shawarma',
            'actif': true,
            'horizon_min': 45,
            'conservation_min': 90,
            'part_pct': 80,
            'lot_min': 2,
            'lot_max': 6,
            'relance': 1,
            'seuil_creux': 2,
            'heure_debut': '12:00',
            'derniere_proposition': '22:30',
            'produits': [
              {'produit_id': 'a', 'nom': '🌯 SHAWARMA', 'portions': 1},
            ],
            'etat': etat,
            'lots_du_jour': [
              {'lance_le': '2026-12-23T19:02:00+00:00', 'quantite': 4, 'report': 0, 'retires': 0, 'propose': 4, 'lance_par': 'Koffi'},
            ],
          },
        ],
        'produits': [
          {'id': 'a', 'nom': '🌯 SHAWARMA', 'activite': 'RESTAURANT', 'poste': 'cuisine'},
          {'id': 'b', 'nom': '🍟 FRITE ALLOCO SHAWARMA', 'activite': 'RESTAURANT', 'poste': 'cuisine'},
          {'id': 'c', 'nom': 'BURGER', 'activite': 'RESTAURANT', 'poste': 'cuisine'},
        ],
      });
    await _ouvrir(tester, repo, _Sons(), const Scaffold(body: VueMiseEnPlace()));

    expect(find.textContaining('1 vendu sur 4'), findsOneWidget);
    expect(find.textContaining('4 préparés · Koffi'), findsOneWidget);
    expect(find.text('90 min'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mep-conservation-plus')));
    await tester.pump();
    expect(find.text('105 min'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('mep-produit-b')), 200);
    await tester.tap(find.byKey(const ValueKey('mep-produit-b')));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('mep-enregistrer')), 200);
    await tester.tap(find.byKey(const ValueKey('mep-enregistrer')));
    await tester.pumpAndSettle();

    expect(repo.enregistre?.conservationMin, 105);
    expect(repo.enregistre?.produits.map((p) => p.produitId), ['a', 'b']);
    expect(repo.enregistre?.parametresJson()['horizon_min'], 45);
    expect(repo.enregistre?.parametresJson()['rappel_min'], 10);
  });

  test('suivi : bilan du jour, lot proposé, rappel après 10 min', () {
    final p = _etat(_prep(attente: 12, enRetard: true, servis: 5, lots: 2, retires: 1)).preparations.single;
    expect(p.enRetard, isTrue);
    expect(p.attenteMin, 12);
    expect(p.texteBilan, 'Aujourd’hui : 2 lots, 5 servis d’avance sur 7 vendus, 1 jeté');
    expect(texteSuivi(p), 'Lot de 4 shawarmas proposé il y a 12 min, pas encore lancé : relancez la cuisine.');

    final frais = _etat(_prep(attente: 3)).preparations.single;
    expect(frais.enRetard, isFalse);
    expect(texteSuivi(frais), 'Lot de 4 shawarmas proposé à la cuisine il y a 3 min.');

    final prets = _etat(_prep(raison: 'en_cours', proposition: null, restants: 3, lot: _lot(restants: 3))).preparations.single;
    expect(texteSuivi(prets), '3 prêts à toaster.');
    expect(prets.texteBilan, 'Aujourd’hui : 1 lot, 0 servi d’avance sur 7 vendus, 0 jeté');

    // Ancienne base (sans 095) : pas de retard, rappel par défaut 10 min.
    final ancien = Map<String, dynamic>.from(_prep())
      ..remove('en_retard')
      ..remove('attente_min')
      ..remove('rappel_min');
    final a = _etat(ancien).preparations.single;
    expect(a.enRetard, isFalse);
    expect(a.rappelMin, 10);
  });

  testWidgets('gérant et admin : carte discrète, sans plein écran ni sonnerie, rappel une seule fois', (tester) async {
    final repo = _Repo(_etat(_prep(raison: 'en_cours', proposition: null, restants: 3, lot: _lot(vendus: 1, restants: 3), servis: 1)));
    final sons = _Sons();
    var ouvert = 0;
    await _ouvrir(tester, repo, sons, Scaffold(body: CarteMiseEnPlace(onOuvrir: () => ouvert++)));

    expect(find.text('Mise en place shawarma'), findsOneWidget);
    expect(find.text('3 prêts à toaster.'), findsOneWidget);
    expect(find.text('Aujourd’hui : 1 lot, 1 servi d’avance sur 7 vendus, 0 jeté'), findsOneWidget);
    expect(find.text('DÉMARREZ'), findsNothing);
    expect(sons.enBoucle, isEmpty);
    expect(sons.notifications, isEmpty);
    await tester.tap(find.byKey(const ValueKey('carte-mise-en-place-p1')));
    expect(ouvert, 1);

    // Un lot proposé attend depuis 12 min : une notification, pas de sonnerie.
    repo.courant = _etat(_prep(attente: 12, enRetard: true, servis: 3, lots: 1));
    final element = tester.element(find.byType(CarteMiseEnPlace));
    final conteneur = ProviderScope.containerOf(element);
    await conteneur.read(etatMiseEnPlaceProvider(null).notifier).rafraichir();
    await tester.pumpAndSettle();
    expect(find.text('Lot de 4 shawarmas proposé il y a 12 min, pas encore lancé : relancez la cuisine.'), findsOneWidget);
    expect(sons.notifications, ['🌯 Shawarma : lot pas encore lancé']);
    expect(sons.enBoucle, isEmpty);

    // Le même lot toujours en retard au rafraîchissement suivant : pas de deuxième rappel.
    repo.courant = _etat(_prep(attente: 13, enRetard: true, servis: 3, lots: 1));
    await conteneur.read(etatMiseEnPlaceProvider(null).notifier).rafraichir();
    await tester.pumpAndSettle();
    expect(sons.notifications, hasLength(1));
  });

  testWidgets('carte de suivi absente sans préparation', (tester) async {
    await _ouvrir(tester, _Repo(const EtatMiseEnPlace()), _Sons(), const Scaffold(body: CarteMiseEnPlace()));
    expect(find.byKey(const ValueKey('carte-mise-en-place-p1')), findsNothing);
  });
}

import 'package:resto_manager/features/defis/data/defis_repository.dart';
import 'package:resto_manager/features/defis/domain/defi.dart';
import 'package:resto_manager/features/defis/presentation/annonces_defis.dart';
import 'package:resto_manager/features/defis/presentation/chemin_defis.dart';
import 'package:resto_manager/features/defis/presentation/defis_providers.dart';
import 'package:resto_manager/features/defis/presentation/vue_defis.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _t0 = DateTime(2026, 12, 23, 19, 30);

Defi _defi({
  String id = 'd1',
  int quantite = 10,
  int vendus = 0,
  DateTime? debut,
  DateTime? fin,
  int bonus = 1000,
  bool gagne = false,
  bool vu = false,
  String? gagnante,
  bool actif = true,
  ModeDefi mode = ModeDefi.chacune,
  List<ProduitDefi> produits = const [ProduitDefi(id: 'shawarma', nom: 'SHAWARMA')],
  List<PalierDefi> paliers = const [],
  Set<int> paliersGagnes = const {},
  int aCollecterCfa = 0,
  int? aCollecterSeuil,
  List<RangDefi> classement = const [],
}) =>
    Defi(
      id: id,
      libelle: '',
      quantite: quantite,
      debut: debut ?? DateTime(2026, 12, 23, 19),
      fin: fin ?? DateTime(2026, 12, 23, 20),
      bonusCfa: bonus,
      mode: mode,
      produits: produits,
      vendus: vendus,
      gagne: gagne,
      vu: vu,
      gagnante: gagnante,
      actif: actif,
      paliers: paliers,
      paliersGagnes: {...paliersGagnes, if (gagne) quantite},
      aCollecterCfa: aCollecterCfa,
      aCollecterSeuil: aCollecterSeuil,
      classement: classement,
    );

MesDefis _mes(List<Defi> defis, {int bonusJour = 0}) => MesDefis(defis: defis, bonusJourCfa: bonusJour, eligible: true);

class _FauxDefis extends MesDefisController {
  _FauxDefis(this.donnees);
  final MesDefis donnees;
  final collectes = <String>[];

  @override
  Future<MesDefis> build() async => donnees;

  @override
  Future<void> rafraichir() async {}

  @override
  Future<void> collecter(String defiId) async => collectes.add(defiId);
}

Widget _app(MesDefis donnees, Widget enfant) => ProviderScope(
      overrides: [
        mesDefisProvider.overrideWith(() => _FauxDefis(donnees)),
        horlogeDefisProvider.overrideWith((ref) => Stream.value(_t0)),
        maintenantDefisProvider.overrideWith((ref) => _t0),
      ],
      child: MaterialApp(home: Scaffold(body: enfant)),
    );

void main() {
  group('Defi', () {
    test('lecture du JSON de mes_defis', () {
      final m = MesDefis.depuisJson({
        'maintenant': '2026-12-23T19:30:00+00:00',
        'eligible': true,
        'bonus_jour_cfa': 1500,
        'defis': [
          {
            'id': 'a',
            'titre': '',
            'libelle': '10 × SHAWARMA (19:00–20:00)',
            'quantite': 10,
            'debut': '2026-12-23T19:00:00+00:00',
            'fin': '2026-12-23T20:00:00+00:00',
            'bonus_cfa': 1000,
            'mode': 'premiere',
            'actif': true,
            'produits': [
              {'id': 'p1', 'nom': 'SHAWARMA'},
              {'id': 'p2', 'nom': 'SHAWARMA POULET'},
            ],
            'vendus': 7,
            'gagne': false,
            'vu': false,
          },
        ],
      }, recuLe: DateTime.parse('2026-12-23T19:29:00+00:00'));
      final d = m.defis.single;
      expect(m.bonusJourCfa, 1500);
      expect(m.decalageHorloge, const Duration(minutes: 1));
      expect(d.mode, ModeDefi.premiere);
      expect(d.restant, 3);
      expect(d.progression, closeTo(0.7, 0.001));
      expect(d.nomProduits, 'SHAWARMA ou SHAWARMA POULET');
      expect(d.contient('p2'), isTrue);
    });

    test('états du chemin', () {
      expect(_defi().etat(DateTime(2026, 12, 23, 18)), EtatDefi.aVenir);
      expect(_defi().etat(_t0), EtatDefi.enCours);
      expect(_defi().etat(DateTime(2026, 12, 23, 20)), EtatDefi.manque);
      expect(_defi(gagne: true).etat(DateTime(2026, 12, 23, 21)), EtatDefi.reussi);
      expect(_defi(gagnante: 'Evelyne').etat(_t0), EtatDefi.pris);
      expect(_defi(actif: false).etat(_t0), EtatDefi.arrete);
    });

    test('défi mis en avant, bonus en jeu, produits en défi', () {
      final m = _mes([
        _defi(id: 'fini', gagne: true, debut: DateTime(2026, 12, 23, 15), fin: DateTime(2026, 12, 23, 18)),
        _defi(id: 'long', fin: DateTime(2026, 12, 23, 22), bonus: 500),
        _defi(id: 'court', bonus: 1000),
        _defi(id: 'apres', debut: DateTime(2026, 12, 23, 21), fin: DateTime(2026, 12, 23, 22), bonus: 2000,
            produits: const [ProduitDefi(id: 'awoyo', nom: 'AWOYO')]),
        _defi(id: 'arrete', actif: false),
      ]);
      expect(m.chemin.map((d) => d.id), ['fini', 'long', 'court', 'apres']);
      expect(m.enAvant(_t0)!.id, 'court'); // finit le plus tôt
      expect(m.bonusEnJeu(_t0), 3500);
      final p = m.produitsEnDefi(_t0);
      expect(p.keys, ['shawarma']);
      expect(p['shawarma']!.id, 'court'); // le plus gros bonus
    });
  });

  group('Paliers et course', () {
    test('prochain palier, rappel vers le palier, course', () {
      final d = _defi(vendus: 2, paliers: const [PalierDefi(seuil: 3, bonusCfa: 200), PalierDefi(seuil: 6, bonusCfa: 300)],
          classement: const [RangDefi(nom: 'Catherine', vendus: 4), RangDefi(nom: 'Moi', vendus: 2, moi: true)]);
      expect(d.prochainPalier!.seuil, 3);
      expect(d.restantProchain, 1);
      expect(d.bonusTotalCfa, 1500);
      expect(phraseRestant(d), 'Encore 1 SHAWARMA avant 20:00 pour gagner 200\u00A0F');
      expect(d.monRang, 2);
      expect(phraseCourse(d), 'Course : vous êtes 2e · Catherine mène avec 4');
      final a = AnnoncesDefis.calculer(_mes([d]), maintenant: _t0);
      expect(a.single.titre, 'Plus qu\'une vente !');
      final d4 = _defi(vendus: 4, paliers: d.paliers, paliersGagnes: const {3});
      expect(d4.prochainPalier!.seuil, 6);
      expect(AnnoncesDefis.calculer(_mes([d4]), maintenant: _t0, deja: {a.single.cle}).single.titre, 'Plus que 2 ventes !');
      expect(_mes([d4]).bonusEnJeu(_t0), 1300);
    });

    test('course perdue mais paliers encore ouverts : le défi reste en cours', () {
      final d = _defi(vendus: 2, mode: ModeDefi.premiere, gagnante: 'Evelyne',
          paliers: const [PalierDefi(seuil: 3, bonusCfa: 200)]);
      expect(d.etat(_t0), EtatDefi.enCours);
      final d2 = _defi(vendus: 3, mode: ModeDefi.premiere, gagnante: 'Evelyne',
          paliers: const [PalierDefi(seuil: 3, bonusCfa: 200)], paliersGagnes: const {3});
      expect(d2.etat(_t0), EtatDefi.pris);
    });
  });

  group('Rappels', () {
    test('nouveau défi, puis « plus que 3/2/1 », jamais deux fois le même', () {
      var deja = <String>{};
      List<AnnonceDefi> tour(Defi d, [DateTime? quand]) {
        final a = AnnoncesDefis.calculer(_mes([d]), maintenant: quand ?? _t0, deja: deja);
        deja = {...deja, for (final x in a) x.cle};
        return a;
      }

      final n = tour(_defi(vendus: 0));
      expect(n.single.type, TypeAnnonceDefi.nouveau);
      expect(n.single.texte, 'Vendez 10 SHAWARMA avant 20:00.');
      expect(tour(_defi(vendus: 2)), isEmpty);
      final p3 = tour(_defi(vendus: 7));
      expect(p3.single.type, TypeAnnonceDefi.proche);
      expect(p3.single.titre, 'Plus que 3 ventes !');
      expect(p3.single.texte, 'Encore 3 SHAWARMA avant 20:00 pour gagner 1\u00A0000\u00A0F');
      expect(tour(_defi(vendus: 7)), isEmpty);
      expect(tour(_defi(vendus: 9)).single.titre, 'Plus qu\'une vente !');
      expect(tour(_defi(vendus: 10, gagne: true)), isEmpty);
    });

    test('dernières minutes et course perdue', () {
      final fin = AnnoncesDefis.calculer(_mes([_defi(vendus: 2)]),
          maintenant: DateTime(2026, 12, 23, 19, 50), deja: {'nouveau:d1'});
      expect(fin.single.type, TypeAnnonceDefi.dernieresMinutes);
      final pris = AnnoncesDefis.calculer(_mes([_defi(gagnante: 'Evelyne', mode: ModeDefi.premiere)]), maintenant: _t0);
      expect(pris.single.titre, 'Défi gagné par Evelyne');
      expect(AnnoncesDefis.calculer(_mes([_defi(debut: DateTime(2026, 12, 23, 21), fin: DateTime(2026, 12, 23, 22))]),
          maintenant: _t0), isEmpty);
    });
  });

  group('Écrans serveuse', () {
    testWidgets('bandeau : rappel du défi en cours, puis le chemin complet', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      final m = _mes([
        _defi(id: 'a', gagne: true, vu: true, vendus: 20, quantite: 20, debut: DateTime(2026, 12, 23, 15),
            fin: DateTime(2026, 12, 23, 19), produits: const [ProduitDefi(id: 'awoyo', nom: 'AWOYO')]),
        _defi(id: 'b', vendus: 7),
        _defi(id: 'c', debut: DateTime(2026, 12, 23, 21), fin: DateTime(2026, 12, 23, 22), bonus: 2000),
      ], bonusJour: 1000);
      await tester.pumpWidget(_app(m, const Column(children: [BandeauDefis()])));
      await tester.pump();
      expect(find.text('1\u00A0000\u00A0F'), findsOneWidget);
      expect(find.textContaining('Encore 3 SHAWARMA avant 20:00 pour gagner 1\u00A0000\u00A0F'), findsOneWidget);
      expect(find.byType(NoeudDefi), findsNWidgets(3));

      await tester.tap(find.byType(BandeauDefis));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Mes défis du jour'), findsOneWidget);
      expect(find.text('DÉFI DU MOMENT'), findsOneWidget);
      expect(find.text('Plus que 3 pour 1\u00A0000\u00A0F'), findsOneWidget);
      expect(find.text('Le chemin du jour'), findsOneWidget);
      expect(find.text('Coffre du jour'), findsOneWidget);
    });

    testWidgets('bandeau caché sans défi ou pour le gérant', (tester) async {
      await tester.pumpWidget(_app(MesDefis.vide, const Column(children: [BandeauDefis()])));
      await tester.pump();
      expect(find.byType(NoeudDefi), findsNothing);
      await tester.pumpWidget(_app(
          MesDefis(defis: [_defi()], bonusJourCfa: 0, eligible: false), const Column(children: [BandeauDefis()])));
      await tester.pump();
      expect(find.byType(NoeudDefi), findsNothing);
    });

    testWidgets('pastille « Défi 3 » sur la tuile d\'un produit en défi', (tester) async {
      await tester.pumpWidget(_app(
        _mes([_defi(vendus: 7)]),
        const Column(children: [
          SizedBox(width: 160, height: 100, child: PastilleDefi(produitId: 'shawarma', child: Placeholder())),
          SizedBox(width: 160, height: 100, child: PastilleDefi(produitId: 'awoyo', child: Placeholder())),
        ]),
      ));
      await tester.pump();
      expect(find.text('Défi 3'), findsOneWidget);
    });

    testWidgets('victoire : Collecter ouvre le coffre et montre le gain', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => afficherDefiReussi(context, _defi(vendus: 10, gagne: true)),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Défi réussi !'), findsOneWidget);
      await tester.tap(find.text('Collecter'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('+1\u00A0000\u00A0F'), findsOneWidget);
      await tester.tap(find.text('Continuer à vendre'));
      await tester.pumpAndSettle();
      expect(find.text('Défi réussi !'), findsNothing);
    });

    testWidgets('palier atteint : le coffre montre le gain du palier', (tester) async {
      final d = _defi(vendus: 3, paliers: const [PalierDefi(seuil: 3, bonusCfa: 200), PalierDefi(seuil: 6, bonusCfa: 300)],
          paliersGagnes: const {3}, aCollecterCfa: 200, aCollecterSeuil: 3);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) =>
              TextButton(onPressed: () => afficherDefiReussi(context, d), child: const Text('go')),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Palier atteint !'), findsOneWidget);
      expect(find.text('3 SHAWARMA vendus. Prochain gain à 6 !'), findsOneWidget);
      await tester.tap(find.text('Collecter'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('+200\u00A0F'), findsOneWidget);
    });

    testWidgets('défi du moment : course et ajout rapide', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      final ajoutes = <String>[];
      final m = _mes([
        _defi(vendus: 5, paliers: const [PalierDefi(seuil: 3, bonusCfa: 200)], paliersGagnes: const {3},
            classement: const [
              RangDefi(nom: 'Catherine', vendus: 7),
              RangDefi(nom: 'Evelyne', vendus: 5, moi: true),
              RangDefi(nom: 'Afi', vendus: 1),
            ]),
      ]);
      await tester.pumpWidget(_app(m, Builder(
        builder: (context) => TextButton(
          onPressed: () => ouvrirCheminDefis(context, onAjouter: ajoutes.add),
          child: const Text('go'),
        ),
      )));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('La course'), findsOneWidget);
      expect(find.text('Vous'), findsOneWidget);
      expect(find.text('Plus que 5 pour 1\u00A0000\u00A0F'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'SHAWARMA'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(ajoutes, ['shawarma']);
    });
  });

  group('Gérant', () {
    testWidgets('formulaire : choisir les shawarmas et lancer', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      NouveauDefi? cree;
      final donnees = DefisEquipeJour(
        restaurantId: 'r',
        jour: DateTime(2026, 12, 23),
        defis: const [],
        serveuses: const [ServeuseDefi(id: 's1', nom: 'Catherine')],
        produits: const [
          ProduitCatalogueDefi(id: 'p1', nom: 'SHAWARMA', prix: 1500, activite: 'RESTAURANT'),
          ProduitCatalogueDefi(id: 'p2', nom: 'SHAWARMA POULET', prix: 1500, activite: 'RESTAURANT'),
          ProduitCatalogueDefi(id: 'p3', nom: 'AWOYO', prix: 900, activite: 'BIERES'),
        ],
      );
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => cree = await showModalBottomSheet<NouveauDefi>(
              context: context,
              isScrollControlled: true,
              builder: (_) => FormulaireDefi(donnees: donnees, jour: DateTime(2027, 1, 2)),
            ),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      // Sans produit : refus.
      await tester.tap(find.text('Lancer le défi'));
      await tester.pump();
      expect(find.text('Choisissez au moins un produit.'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'shaw');
      await tester.pump();
      expect(find.text('AWOYO'), findsNothing);
      await tester.tap(find.text('Tout cocher « shaw »'));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add).last);
      await tester.pump();
      await tester.ensureVisible(find.text('2\u00A0000\u00A0F'));
      await tester.pump();
      await tester.tap(find.text('2\u00A0000\u00A0F'));
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Gains par étapes (paliers)'), 150,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Gains par étapes (paliers)'));
      await tester.pump();
      // Par défaut, le défi revient chaque jour.
      expect(find.text('Répéter chaque jour'), findsOneWidget);
      await tester.tap(find.textContaining('Chaque jour : 11 en 19:00–20:00'));
      await tester.pumpAndSettle();

      expect(cree, isNotNull);
      expect(cree!.produitIds.toSet(), {'p1', 'p2'});
      expect(cree!.quantite, 11);
      expect(cree!.heureDebut, '19:00');
      expect(cree!.heureFin, '20:00');
      expect(cree!.bonusCfa, 2000);
      expect(cree!.mode, ModeDefi.chacune);
      expect(cree!.utilisateurId, isNull);
      // 30 % et 60 % de 11 -> 3 et 7 ; 20 % et 30 % de 2 000 F.
      expect(cree!.paliers, const [PalierDefi(seuil: 3, bonusCfa: 400), PalierDefi(seuil: 7, bonusCfa: 600)]);
      expect(cree!.chaqueJour, isTrue);
    });

    testWidgets('formulaire : défi d\'un seul jour', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      NouveauDefi? cree;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => cree = await showModalBottomSheet<NouveauDefi>(
              context: context,
              isScrollControlled: true,
              builder: (_) => FormulaireDefi(donnees: _equipe(), jour: DateTime(2027, 1, 2)),
            ),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SHAWARMA'));
      await tester.pump();
      await tester.ensureVisible(find.text('Répéter chaque jour'));
      await tester.tap(find.text('Répéter chaque jour'));
      await tester.pump();
      expect(find.textContaining('Seulement le'), findsOneWidget);
      await tester.tap(find.textContaining('Lancer : 10 en 19:00–20:00'));
      await tester.pumpAndSettle();
      expect(cree!.chaqueJour, isFalse);
    });

    test('défis permanents : lecture du JSON et message de lancement', () {
      final j = DefisEquipeJour.depuisJson({
        'restaurant_id': 'r',
        'jour': '2026-12-24',
        'defis': [
          {'id': 'd1', 'quantite': 10, 'debut': '2026-12-24T19:00:00Z', 'fin': '2026-12-24T20:00:00Z',
           'bonus_cfa': 1000, 'mode': 'chacune', 'quotidien_id': 'q1', 'produits': [], 'serveuses': []},
        ],
        'quotidiens': [
          {'id': 'q1', 'titre': '', 'quantite': 10, 'heure_debut': '19:00', 'heure_fin': '20:00', 'bonus_cfa': 1000,
           'mode': 'premiere', 'paliers': [{'quantite': 3, 'bonus_cfa': 200}], 'en_pause': true,
           'produits': [{'id': 'p1', 'nom': 'SHAWARMA'}], 'bonus_verses_cfa': 3000},
        ],
      });
      expect(j.defis.single.defi.chaqueJour, isTrue);
      final q = j.quotidiens.single;
      expect(q.enPause, isTrue);
      expect(q.mode, ModeDefi.premiere);
      expect(q.paliers.single.seuil, 3);
      expect(q.nomProduits, 'SHAWARMA');
      expect(q.bonusVersesCfa, 3000);
      final m = q.commeModele(DateTime(2026, 12, 25)).defi;
      expect(m.debut, DateTime(2026, 12, 25, 19));
      expect(m.fin, DateTime(2026, 12, 25, 20));

      NouveauDefi n(String debut, String fin, {bool chaque = true}) => NouveauDefi(
          produitIds: const ['p1'], quantite: 10, jour: DateTime(2026, 12, 24),
          heureDebut: debut, heureFin: fin, bonusCfa: 1000, chaqueJour: chaque);
      final midi = DateTime(2026, 12, 24, 13, 40);
      expect(messageDefiLance(n('19:00', '20:00'), midi), contains('revient chaque jour'));
      expect(messageDefiLance(n('10:00', '12:00'), midi), contains('commence demain à 10:00'));
      expect(messageDefiLance(n('22:00', '02:00'), midi), contains('revient chaque jour'));
      expect(messageDefiLance(n('10:00', '12:00', chaque: false), midi), contains('les serveuses le voient'));
    });

    testWidgets('section gérant : mettre en pause puis reprendre un défi permanent', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      final repo = _FauxRepo();
      await tester.pumpWidget(ProviderScope(
        overrides: [defisRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: Scaffold(body: VueDefis())),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('Chaque jour, jusqu\'à la pause'), findsOneWidget);
      expect(find.text('Actif'), findsOneWidget);
      expect(find.textContaining('Chaque jour 19:00–20:00'), findsOneWidget);
      // Le défi du jour issu du défi permanent est marqué « Chaque jour ».
      expect(find.textContaining('Chaque jour · '), findsOneWidget);

      await tester.tap(find.text('Mettre en pause'));
      await tester.pumpAndSettle();
      expect(find.text('Mettre ce défi en pause ?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Mettre en pause'));
      await tester.pumpAndSettle();
      expect(repo.actions, ['q1:pause']);
      expect(find.text('En pause'), findsOneWidget);

      await tester.tap(find.text('Reprendre'));
      await tester.pumpAndSettle();
      expect(repo.actions, ['q1:pause', 'q1:reprendre']);
      expect(find.text('Actif'), findsOneWidget);
      expect(find.text('Défi repris : il revient chaque jour.'), findsOneWidget);
    });
  });
}

DefisEquipeJour _equipe({bool enPause = false}) => DefisEquipeJour(
      restaurantId: 'r',
      jour: DateUtils.dateOnly(DateTime.now()),
      defis: [
        DefiEquipe(
          defi: Defi(
            id: 'd1',
            libelle: '',
            quantite: 10,
            debut: DateUtils.dateOnly(DateTime.now()).add(const Duration(hours: 19)),
            fin: DateUtils.dateOnly(DateTime.now()).add(const Duration(hours: 20)),
            bonusCfa: 1000,
            mode: ModeDefi.chacune,
            produits: const [ProduitDefi(id: 'p1', nom: 'SHAWARMA')],
            actif: !enPause,
            quotidienId: 'q1',
          ),
          utilisateurId: null,
          serveuses: const [SuiviServeuse(id: 's1', nom: 'Catherine', vendus: 4, gagne: false)],
          bonusVersesCfa: 0,
        ),
      ],
      serveuses: const [ServeuseDefi(id: 's1', nom: 'Catherine')],
      produits: const [ProduitCatalogueDefi(id: 'p1', nom: 'SHAWARMA', prix: 1500, activite: 'RESTAURANT')],
      quotidiens: [
        DefiQuotidien(
          id: 'q1',
          quantite: 10,
          heureDebut: '19:00',
          heureFin: '20:00',
          bonusCfa: 1000,
          produits: const [ProduitDefi(id: 'p1', nom: 'SHAWARMA')],
          enPause: enPause,
        ),
      ],
    );

class _FauxRepo implements DefisRepository {
  final actions = <String>[];
  bool _pause = false;

  @override
  Future<DefisEquipeJour> defisEquipe({DateTime? jour, String? restaurantId}) async => _equipe(enPause: _pause);

  @override
  Future<void> gererQuotidien(String id, String action, {String? restaurantId}) async {
    actions.add('$id:$action');
    _pause = action == 'pause';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

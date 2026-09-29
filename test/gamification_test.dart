import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/features/auth/domain/entities/role_employe.dart';
import 'package:resto_manager/features/equipe/domain/gamification.dart';
import 'package:resto_manager/features/equipe/presentation/barre_objectif.dart';
import 'package:resto_manager/features/equipe/presentation/challenge_equipe.dart';
import 'package:resto_manager/features/equipe/presentation/gamification_providers.dart';
import 'package:resto_manager/features/equipe/presentation/section_primes.dart';

class _FauxJeu implements GamificationRepository {
  String? moisValide;
  List<PrimeProposee>? primesValidees;

  @override
  Future<ProgressionObjectifs> progression() async => const ProgressionObjectifs(
        objectifJour: 250000,
        objectifSemaine: 1500000,
        primeEquipeJour: 0,
        caJour: 185000,
        caSemaine: 600000,
      );

  @override
  Future<ParametresJeu> parametres() async => const ParametresJeu(
        objectifJour: 250000,
        objectifSemaine: 1500000,
        primeEquipeJour: 0,
        activitesChallenge: [('g', 'Glacier'), ('b', 'Bar')],
        primeOr: 2500,
        primeArgent: 1500,
        primeBronze: 1000,
        primeCategorie: 2500,
      );

  @override
  Future<void> definirParametres(ParametresJeu p) async {}

  @override
  Future<ChallengeEquipe> challenge(PeriodeChallenge periode) async => ChallengeEquipe(
        debut: DateTime(2026, 9),
        moiId: 'u2',
        classement: const [
          PerformanceVendeur(
              id: 'u1', nom: 'Awa', role: RoleEmploye.serveuse, nbCommandes: 55, ca: 209600, ventesAdditionnelles: 44, caAdditionnel: 49900),
          PerformanceVendeur(
              id: 'u2', nom: 'Mariam', role: RoleEmploye.serveuse, nbCommandes: 30, ca: 90000, ventesAdditionnelles: 20, caAdditionnel: 20000),
          PerformanceVendeur(
              id: 'u3', nom: 'Seydou', role: RoleEmploye.brochettier, nbCommandes: 9, ca: 20000, ventesAdditionnelles: 3, caAdditionnel: 3000),
          PerformanceVendeur(
              id: 'u4', nom: 'Ali', role: RoleEmploye.serveuse, nbCommandes: 2, ca: 5000, ventesAdditionnelles: 0, caAdditionnel: 0),
        ],
      );

  @override
  Future<PrimesMois> primes(String mois) async => PrimesMois(
        mois: mois,
        suggestions: const [
          PrimeProposee(utilisateurId: 'u1', nom: 'Awa', montant: 2500, motif: 'Serveuse du mois : 1re aux ventes additionnelles (44)'),
          PrimeProposee(utilisateurId: 'u1', nom: 'Awa', montant: 2500, motif: 'Meilleure vente Glacier du mois (28)'),
          PrimeProposee(utilisateurId: 'u2', nom: 'Mariam', montant: 1500, motif: '2e aux ventes additionnelles (20)'),
        ],
        validees: primesValidees ?? const [],
      );

  @override
  Future<void> validerPrimes(String mois, List<PrimeProposee> primes) async {
    moisValide = mois;
    primesValidees = primes;
  }
}

Future<void> _afficher(WidgetTester tester, _FauxJeu repo, Widget enfant) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [gamificationRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(home: Scaffold(body: enfant)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('message de motivation selon objectif et prime d’équipe', () {
    const base = ProgressionObjectifs(
        objectifJour: 250000, objectifSemaine: 0, primeEquipeJour: 5000, caJour: 185000, caSemaine: 0);
    expect(base.pourcentJour, 74);
    expect(base.message, contains('pour débloquer la prime du jour'));
    expect(base.message, contains('65'));
    const atteint = ProgressionObjectifs(
        objectifJour: 250000, objectifSemaine: 0, primeEquipeJour: 5000, caJour: 260000, caSemaine: 0);
    expect(atteint.objectifJourAtteint, isTrue);
    expect(atteint.message, contains('Prime d’équipe débloquée'));
    expect(moisDe(DateTime(2026, 1, 15)), '2026-01');
  });

  testWidgets('barre d’objectif : pourcentage et message', (tester) async {
    await _afficher(tester, _FauxJeu(), const BarreObjectif());
    expect(find.text('74 % de l’objectif du jour'), findsOneWidget);
    expect(find.byKey(const ValueKey('message-objectif')), findsOneWidget);
    expect(find.textContaining('pour atteindre l’objectif du jour'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('classement : médailles, leader « Serveuse du mois », moi mis en avant', (tester) async {
    await _afficher(tester, _FauxJeu(), const ChallengeEquipeVue());
    expect(find.byKey(const ValueKey('leader-challenge')), findsOneWidget);
    expect(find.text('Serveuse du mois'), findsOneWidget);
    expect(find.text('🥇'), findsOneWidget);
    expect(find.text('🥈'), findsOneWidget);
    expect(find.text('🥉'), findsOneWidget);
    expect(find.text('Mariam (moi)'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.text('Cette semaine'));
    await tester.pumpAndSettle();
    expect(find.text('Leader de la semaine'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('primes du mois : le manager ajuste, retire puis valide', (tester) async {
    final repo = _FauxJeu();
    await _afficher(
      tester,
      repo,
      SingleChildScrollView(child: SectionPrimes(maintenant: DateTime(2026, 9, 28))),
    );
    expect(find.textContaining('Meilleure vente Glacier du mois'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('prime-0')), '3000');
    await tester.tap(find.byTooltip('Retirer').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('valider-primes')));
    await tester.pumpAndSettle();

    expect(repo.moisValide, '2026-09');
    expect(repo.primesValidees!.map((p) => p.montant), [3000, 2500]);
    expect(find.text('Revalider les primes du mois'), findsOneWidget);
    expect(find.textContaining('Awa : +'), findsNWidgets(2));
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/config/app_constants.dart';
import 'package:resto_manager/shared/widgets/confirmation_sortie.dart';

void main() {
  late List<String> appelsSysteme;

  setUp(() {
    appelsSysteme = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (appel) async {
        appelsSysteme.add(appel.method);
        return null;
      },
    );
  });

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));

  Future<void> retourAndroid(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  test('nom officiel de l’application', () => expect(AppConstants.nomApplication, 'BIK Resto'));

  testWidgets('écran principal : retour -> « Quitter BIK Resto ? », Annuler reste, Quitter ferme', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: ConfirmationSortie(child: Scaffold(body: Text('Accueil'))),
    ));

    await retourAndroid(tester);
    expect(find.text('Quitter BIK Resto ?'), findsOneWidget);
    expect(find.text('Voulez-vous vraiment sortir de l’application BIK Resto ?'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(find.text('Quitter BIK Resto ?'), findsNothing);
    expect(find.text('Accueil'), findsOneWidget);
    expect(appelsSysteme, isNot(contains('SystemNavigator.pop')));

    await retourAndroid(tester);
    await tester.tap(find.text('Quitter'));
    await tester.pumpAndSettle();
    expect(appelsSysteme, contains('SystemNavigator.pop'));
  });

  testWidgets('retour interne (onglet, section) prioritaire : pas de dialogue', (tester) async {
    var retours = 0;
    await tester.pumpWidget(MaterialApp(
      home: ConfirmationSortie(onRetour: () => retours++, child: const Scaffold(body: Text('Mes commandes'))),
    ));
    await retourAndroid(tester);
    expect(retours, 1);
    expect(find.text('Quitter BIK Resto ?'), findsNothing);
  });

  testWidgets('sous-écran : le retour revient simplement à l’écran précédent', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ConfirmationSortie(
        child: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Détail'))),
              ),
              child: const Text('Ouvrir le détail'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Ouvrir le détail'));
    await tester.pumpAndSettle();
    expect(find.text('Détail'), findsOneWidget);

    await retourAndroid(tester);
    expect(find.text('Détail'), findsNothing);
    expect(find.text('Ouvrir le détail'), findsOneWidget);
    expect(find.text('Quitter BIK Resto ?'), findsNothing);
  });
}

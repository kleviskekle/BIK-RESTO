import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/notifications/alerte_systeme.dart';
import 'package:resto_manager/core/notifications/alertes_sonores.dart';
import 'package:resto_manager/core/notifications/veille_commandes.dart';

class _Systeme implements AlerteSysteme {
  final appels = <String>[];
  @override
  Future<PermissionsAlerte?> permissions() async => null;
  @override
  Future<void> ouvrirReglage(ReglageAlerte reglage) async {}
  @override
  Future<void> demarrerVeille() async {}
  @override
  Future<void> arreterVeille() async {}
  @override
  Future<void> alerter({required SonAlerte son, required String titre, required String texte}) async =>
      appels.add('alerter:${son.name}:$titre');
  @override
  Future<void> retirerNotification() async => appels.add('retirer');
  @override
  Future<void> finAlerte() async => appels.add('fin');
}

AttenteBloquante _a(String id) =>
    AttenteBloquante(id: id, son: SonAlerte.clocheCuisine, titre: 'Nouvelle commande $id', texte: '');

void main() {
  late List<AttenteBloquante> serveur;
  late _Systeme systeme;
  late StreamController<void> evenements;
  late VeilleCommandes veille;

  setUp(() {
    serveur = [];
    systeme = _Systeme();
    evenements = StreamController<void>.broadcast();
    veille = VeilleCommandes(
      aTraiter: () async => serveur,
      systeme: systeme,
      evenements: evenements.stream,
      intervalle: const Duration(seconds: 15),
    );
  });

  tearDown(() => veille.liberer());

  test('au premier plan : aucune alerte système (l’écran bloquant s’en charge)', () async {
    serveur = [_a('1')];
    await veille.verifier();
    expect(systeme.appels, isEmpty);
  });

  test('en arrière-plan : une nouvelle commande ramène l’application au premier plan', () async {
    await veille.changerEtat(AppLifecycleState.paused);
    serveur = [_a('1')];
    await veille.verifier();
    expect(systeme.appels, ['alerter:clocheCuisine:Nouvelle commande 1']);

    // Déjà signalée : pas de nouvelle alerte ; une 2e arrivée en déclenche une.
    await veille.verifier();
    serveur = [_a('1'), _a('2')];
    await veille.verifier();
    expect(systeme.appels.length, 2);
    expect(systeme.appels.last, 'alerter:clocheCuisine:Nouvelle commande 2');
  });

  test('ce qui attendait déjà avant la mise en arrière-plan ne relance pas l’application', () async {
    serveur = [_a('ancienne')];
    await veille.changerEtat(AppLifecycleState.paused);
    await veille.verifier();
    expect(systeme.appels, isEmpty);
  });

  test('retour au premier plan : notification retirée, plus de contrôle', () async {
    await veille.changerEtat(AppLifecycleState.paused);
    await veille.changerEtat(AppLifecycleState.resumed);
    expect(systeme.appels, ['retirer']);
    serveur = [_a('1')];
    await veille.verifier();
    expect(systeme.appels, ['retirer']);
  });

  test('plusieurs arrivées d’un coup : une seule alerte avec le nombre', () async {
    await veille.changerEtat(AppLifecycleState.hidden);
    serveur = [_a('1'), _a('2'), _a('3')];
    await veille.verifier();
    expect(systeme.appels, ['alerter:clocheCuisine:3 commandes à traiter']);
  });

  test('événement temps réel en arrière-plan : contrôle déclenché', () async {
    await veille.changerEtat(AppLifecycleState.paused);
    serveur = [_a('1')];
    evenements.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(systeme.appels, ['alerter:clocheCuisine:Nouvelle commande 1']);
  });
}

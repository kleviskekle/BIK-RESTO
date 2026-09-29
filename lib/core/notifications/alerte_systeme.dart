import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'alertes_sonores.dart';

/// Autorisations Android utiles aux écrans bloquants.
class PermissionsAlerte {
  const PermissionsAlerte({
    required this.superposition,
    required this.pleinEcran,
    required this.notifications,
    required this.batterie,
  });

  /// « Afficher par-dessus les autres applications » (SYSTEM_ALERT_WINDOW).
  final bool superposition;

  /// Notifications plein écran (USE_FULL_SCREEN_INTENT, Android 14+).
  final bool pleinEcran;

  /// Affichage des notifications (Android 13+).
  final bool notifications;

  /// Application exclue de l'optimisation de la batterie (veille fiable).
  final bool batterie;

  bool get completes => superposition && pleinEcran && notifications && batterie;
}

/// Réglage système à ouvrir pour accorder une autorisation.
enum ReglageAlerte { superposition, pleinEcran, notifications, batterie }

/// Alerte au niveau du système (Android) : fait apparaître l'écran bloquant
/// quand l'application est en arrière-plan, sur une autre application ou
/// l'écran verrouillé. Sans effet ailleurs (web, ordinateur, tests).
/// Ne lève jamais d'erreur.
abstract interface class AlerteSysteme {
  /// null si non applicable (plateforme sans ces autorisations).
  Future<PermissionsAlerte?> permissions();

  Future<void> ouvrirReglage(ReglageAlerte reglage);

  /// Service de veille : garde la réception des commandes active en arrière-plan.
  Future<void> demarrerVeille();
  Future<void> arreterVeille();

  /// Écran allumé, application ramenée au premier plan (par-dessus l'écran
  /// verrouillé), notification plein écran qui sonne en boucle.
  Future<void> alerter({required SonAlerte son, required String titre, required String texte});

  /// Retire la notification (l'application est revenue au premier plan :
  /// l'écran bloquant prend le relais).
  Future<void> retirerNotification();

  /// File vide : notification retirée, fin de l'affichage sur écran verrouillé.
  Future<void> finAlerte();
}

final alerteSystemeProvider = Provider<AlerteSysteme>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? AlerteAndroid() : const AlerteInactive(),
);

class AlerteInactive implements AlerteSysteme {
  const AlerteInactive();
  @override
  Future<PermissionsAlerte?> permissions() async => null;
  @override
  Future<void> ouvrirReglage(ReglageAlerte reglage) async {}
  @override
  Future<void> demarrerVeille() async {}
  @override
  Future<void> arreterVeille() async {}
  @override
  Future<void> alerter({required SonAlerte son, required String titre, required String texte}) async {}
  @override
  Future<void> retirerNotification() async {}
  @override
  Future<void> finAlerte() async {}
}

class AlerteAndroid implements AlerteSysteme {
  static const _canal = MethodChannel('resto_manager/alerte_systeme');

  Future<T?> _appeler<T>(String methode, [Map<String, Object?>? arguments]) async {
    try {
      return await _canal.invokeMethod<T>(methode, arguments);
    } catch (e) {
      // Canal absent (tests, plateforme non gérée) ou refus du système.
      debugPrint('Alerte système ($methode) indisponible : $e');
      return null;
    }
  }

  @override
  Future<PermissionsAlerte?> permissions() async {
    final m = await _appeler<Map<Object?, Object?>>('permissions');
    if (m == null) return null;
    bool lire(String cle) => m[cle] == true;
    return PermissionsAlerte(
      superposition: lire('superposition'),
      pleinEcran: lire('pleinEcran'),
      notifications: lire('notifications'),
      batterie: lire('batterie'),
    );
  }

  @override
  Future<void> ouvrirReglage(ReglageAlerte reglage) => _appeler('ouvrirReglage', {'reglage': reglage.name});

  @override
  Future<void> demarrerVeille() => _appeler('demarrerVeille');

  @override
  Future<void> arreterVeille() => _appeler('arreterVeille');

  @override
  Future<void> alerter({required SonAlerte son, required String titre, required String texte}) => _appeler(
        'alerter',
        {'son': son.fichier.replaceAll('.wav', ''), 'titre': titre, 'texte': texte},
      );

  @override
  Future<void> retirerNotification() => _appeler('retirerNotification');

  @override
  Future<void> finAlerte() => _appeler('finAlerte');
}

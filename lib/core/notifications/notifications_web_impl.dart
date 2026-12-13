// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

import 'package:flutter/foundation.dart';

/// Notifications système du navigateur (Notification API).
/// Affiche une pop-up Windows même si l'onglet est en arrière-plan.
class NotificationsWeb {
  const NotificationsWeb._();

  /// Demande la permission au navigateur (dialog unique).
  /// À appeler après le premier geste utilisateur.
  static Future<void> demanderPermission() async {
    try {
      final perm = html.Notification.supported
          ? await html.Notification.requestPermission()
          : 'denied';
      debugPrint('Notifications : permission = $perm');
    } catch (e) {
      debugPrint('Notifications : demande impossible — $e');
    }
  }

  static bool get permissionAccordee =>
      html.Notification.supported &&
      html.Notification.permission == 'granted';

  /// Affiche une notification OS (même onglet en arrière-plan).
  static void afficher({required String titre, String? corps}) {
    if (!permissionAccordee) return;
    try {
      html.Notification(
        titre,
        body: corps,
        icon: 'icons/Icon-192.png',
        tag: 'bik-resto',
      );
    } catch (e) {
      debugPrint('Notifications : affichage impossible — $e');
    }
  }
}

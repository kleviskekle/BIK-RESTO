import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vibration/vibration.dart';

import 'notifications_web.dart';

/// Sonnerie des alertes continues, distincte selon le rôle
/// (fichiers locaux dans assets/sons/).
enum SonAlerte {
  /// Postes de préparation : cloche de cuisine stridente (nouvelle commande).
  clocheCuisine('cloche_cuisine.wav'),

  /// Serveuses / vendeurs : carillon doux (commande prête à récupérer).
  carillonPret('carillon_pret.wav'),

  /// Appel d'un collègue (Appels & Équipes) : sonnerie dynamique.
  appel('sonnerie.wav');

  const SonAlerte(this.fichier);
  final String fichier;
}

/// Sons et vibrations des notifications. Ne lève jamais d'erreur : une alerte
/// qui échoue (navigateur qui bloque le son, appareil sans vibreur) ne doit
/// pas perturber le service.
abstract interface class AlertesSonores {
  /// Bip court (commande passée en préparation, nouvelle commande en supervision).
  Future<void> bip();

  /// Sonnerie unique (commande prête, côté manager).
  Future<void> sonnerie();

  /// Vibration unique. Sur le web, là où le navigateur le permet.
  Future<void> vibrer();

  /// Alerte continue : sonnerie en boucle + vibration répétée, jusqu'à
  /// [arreterAlerte]. [source] identifie l'écran bloquant qui la demande ;
  /// l'alerte tourne tant qu'au moins une source est active. Rappeler avec
  /// la même source ne relance rien. [son] : sonnerie jouée en boucle (celle
  /// de la première source si plusieurs écrans sonnent en même temps).
  Future<void> demarrerAlerteContinue(Object source, SonAlerte son);

  /// Arrête l'alerte continue de [source] (immédiatement si c'est la
  /// dernière). Sans effet si elle n'était pas active : peut être appelé
  /// plusieurs fois (action de l'utilisateur puis dispose).
  Future<void> arreterAlerte(Object source);

  /// Envoie une notification OS (navigateur / système).
  /// Ne fait rien si la permission n'a pas été accordée.
  void notifier({required String titre, String? corps});

  /// Demande la permission une seule fois (à appeler après connexion).
  Future<void> demanderPermissionNotifications();
}

final alertesSonoresProvider = Provider<AlertesSonores>((ref) {
  final alertes = AlertesAudioplayers();
  ref.onDispose(alertes.liberer);
  return alertes;
});

class AlertesAudioplayers implements AlertesSonores {
  /// Intervalle de répétition de la vibration (motif ≈ 1,7 s + pause).
  static const _rythmeVibration = Duration(milliseconds: 2500);
  static const _motif = [0, 500, 200, 500, 200, 300];

  AudioPlayer? _lecteur;
  AudioPlayer? _lecteurBoucle;
  final _sources = <Object>{};
  Timer? _vibreur;

  AudioPlayer get _joueur => _lecteur ??= AudioPlayer()..setReleaseMode(ReleaseMode.stop);

  bool _permissionDemandee = false;

  /// Demande la permission une fois, silencieusement (pas de relance).
  void _demanderPermissionSiNecessaire() {
    if (_permissionDemandee) return;
    _permissionDemandee = true;
    NotificationsWeb.demanderPermission();
  }

  Future<void> _jouer(String fichier) async {
    try {
      await _joueur.stop();
      await _joueur.play(AssetSource('sons/$fichier'));
    } catch (e) {
      debugPrint('Son indisponible ($fichier) : $e');
    }
  }

  @override
  Future<void> bip() {
    _demanderPermissionSiNecessaire();
    return _jouer('bip.wav');
  }

  @override
  Future<void> sonnerie() => _jouer('sonnerie.wav');

  @override
  Future<void> vibrer() async {
    try {
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(pattern: _motif);
        return;
      }
    } catch (_) {
      // Plateforme sans plugin de vibration : retour haptique ci-dessous.
    }
    await HapticFeedback.heavyImpact();
  }

  @override
  void notifier({required String titre, String? corps}) =>
      NotificationsWeb.afficher(titre: titre, corps: corps);

  @override
  Future<void> demanderPermissionNotifications() =>
      NotificationsWeb.demanderPermission();

  @override
  Future<void> demarrerAlerteContinue(Object source, SonAlerte son) async {
    _demanderPermissionSiNecessaire();
    final premiere = _sources.isEmpty;
    _sources.add(source);
    if (!premiere) return;

    // Vibration : tout de suite, puis à intervalle régulier.
    _vibreur?.cancel();
    unawaited(vibrer());
    _vibreur = Timer.periodic(_rythmeVibration, (_) => vibrer());

    // Sonnerie en boucle.
    try {
      final boucle = _lecteurBoucle ??= AudioPlayer();
      await _joueur.stop(); // pas de bip superposé
      await boucle.setReleaseMode(ReleaseMode.loop);
      await boucle.play(AssetSource('sons/${son.fichier}'));
      // Arrêt demandé pendant le démarrage : on coupe aussitôt.
      if (_sources.isEmpty) await boucle.stop();
    } catch (e) {
      debugPrint('Sonnerie continue indisponible : $e');
    }
  }

  @override
  Future<void> arreterAlerte(Object source) async {
    if (!_sources.remove(source) || _sources.isNotEmpty) return;
    _vibreur?.cancel();
    _vibreur = null;
    try {
      await Vibration.cancel();
    } catch (_) {}
    try {
      await _lecteurBoucle?.stop();
    } catch (e) {
      debugPrint('Arrêt de la sonnerie impossible : $e');
    }
  }

  Future<void> liberer() async {
    _sources.clear();
    _vibreur?.cancel();
    try {
      await _lecteur?.dispose();
      await _lecteurBoucle?.dispose();
    } catch (_) {}
  }
}

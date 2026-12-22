import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/mise_a_jour/version_web.dart';
import '../../features/serveuse/presentation/controllers/prise_commande_providers.dart';

/// Version web : détecte une nouvelle mise en ligne et charge la nouvelle
/// version sans que personne n'ait à appuyer sur F5.
///
/// - Toutes les minutes, compare l'empreinte de main.dart.js avec celle du
///   démarrage. Si elle a changé, un bandeau « Nouvelle version » s'affiche
///   avec un bouton « Mettre à jour ».
/// - La page se recharge seule quand personne n'y touche depuis 1 minute et
///   qu'aucun panier n'est en cours : on ne coupe jamais une prise de commande.
/// - Après un rechargement automatique, le navigateur bloque le son tant que
///   personne n'a touché la page. Un écran « Touchez pour continuer » demande
///   donc ce geste, pour que les bips des commandes prêtes sonnent ensuite.
///
/// Sans effet hors web (APK, tests).
class CoucheMiseAJour extends ConsumerStatefulWidget {
  const CoucheMiseAJour({super.key, required this.child});

  final Widget child;

  static const intervalle = Duration(minutes: 1);
  static const inactiviteAvantRecharge = Duration(minutes: 1);

  @override
  ConsumerState<CoucheMiseAJour> createState() => _CoucheMiseAJourState();
}

class _CoucheMiseAJourState extends ConsumerState<CoucheMiseAJour> {
  Timer? _minuterie;
  String? _empreinteDepart;
  bool _nouvelleVersion = false;
  bool _toucherPourContinuer = false;
  DateTime _derniereActivite = DateTime.now();

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    _toucherPourContinuer = rechargeAutomatiqueEnAttente();
    _demarrer();
  }

  Future<void> _demarrer() async {
    _empreinteDepart = await empreinteVersionEnLigne();
    if (!mounted) return;
    _minuterie = Timer.periodic(CoucheMiseAJour.intervalle, (_) => _verifier());
  }

  Future<void> _verifier() async {
    if (_empreinteDepart == null) {
      _empreinteDepart = await empreinteVersionEnLigne();
      return;
    }
    if (!_nouvelleVersion) {
      final actuelle = await empreinteVersionEnLigne();
      if (!mounted) return;
      if (actuelle != null && actuelle != _empreinteDepart) {
        setState(() => _nouvelleVersion = true);
      }
    }
    if (_nouvelleVersion && _peutRechargerSeul()) {
      marquerRechargeAutomatique();
      rechargerPage();
    }
  }

  bool _peutRechargerSeul() {
    final inactif = DateTime.now().difference(_derniereActivite) >=
        CoucheMiseAJour.inactiviteAvantRecharge;
    bool panierVide;
    try {
      panierVide = ref.read(panierProvider).estVide;
    } catch (_) {
      panierVide = true;
    }
    return inactif && panierVide;
  }

  void _activite() => _derniereActivite = DateTime.now();

  void _continuer() {
    effacerRechargeAutomatique();
    setState(() => _toucherPourContinuer = false);
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return widget.child;
    final schema = Theme.of(context).colorScheme;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _activite(),
      onPointerMove: (_) => _activite(),
      child: Stack(
        children: [
          widget.child,
          if (_nouvelleVersion && !_toucherPourContinuer)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Material(
                  color: schema.primaryContainer,
                  elevation: 4,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      children: [
                        Icon(Icons.system_update, color: schema.onPrimaryContainer),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Nouvelle version disponible',
                            style: TextStyle(color: schema.onPrimaryContainer, fontWeight: FontWeight.w600),
                          ),
                        ),
                        const FilledButton(
                          onPressed: rechargerPage,
                          child: Text('Mettre à jour'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_toucherPourContinuer)
            Positioned.fill(
              child: Material(
                color: Colors.black.withValues(alpha: 0.85),
                child: InkWell(
                  onTap: _continuer,
                  child: const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.touch_app, color: Colors.white, size: 64),
                          SizedBox(height: 16),
                          Text(
                            'Nouvelle version installée',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Touchez l\'écran pour continuer et réactiver le son des alertes',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white70, fontSize: 16),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

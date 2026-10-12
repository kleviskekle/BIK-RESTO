import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/alertes_sonores.dart';
import '../../../core/theme/app_theme.dart';
import '../domain/tache_programmee.dart';
import 'taches_providers.dart';

/// Couche posée au-dessus de toute l'application :
///  * tâche programmée arrivée à échéance → blocage d'écran complet + sonnerie
///    jusqu'au clic sur « Je commence » ;
///  * tâche en cours → bouton flottant « Marquer terminée ».
class CoucheTaches extends ConsumerStatefulWidget {
  const CoucheTaches({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<CoucheTaches> createState() => _CoucheTachesState();
}

class _CoucheTachesState extends ConsumerState<CoucheTaches> {
  TacheProgrammee? _tacheAlerte;
  TacheProgrammee? _tacheEnCours;
  bool _envoi = false;
  Timer? _check;
  late final AlertesSonores _sons;

  @override
  void initState() {
    super.initState();
    _sons = ref.read(alertesSonoresProvider);
    _check = Timer.periodic(const Duration(seconds: 30), (_) => _verifierEcheances());
  }

  @override
  void dispose() {
    _check?.cancel();
    _sons.arreterAlerte(this);
    super.dispose();
  }

  void _verifierEcheances() {
    if (_tacheAlerte != null) return;
    final taches = ref.read(tachesServeuseProvider).valueOrNull ?? [];
    final now = DateTime.now();
    final due = taches.where((t) =>
        t.status == StatutTache.pending &&
        t.executionTime.isBefore(now) &&
        t.executionTime.isAfter(now.subtract(const Duration(hours: 2)))).toList();
    if (due.isEmpty || !mounted) return;
    setState(() => _tacheAlerte = due.first);
    _sons.demarrerAlerteContinue(this, SonAlerte.appel);
    HapticFeedback.heavyImpact();
  }

  Future<void> _commencer() async {
    final tache = _tacheAlerte;
    if (tache == null) return;
    setState(() {
      _envoi = true;
    });
    _sons.arreterAlerte(this);
    try {
      await ref.read(actionsTachesProvider).demarrerTache(tache.id);
      if (mounted) {
        setState(() {
          _tacheAlerte = null;
          _tacheEnCours = tache;
          _envoi = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _envoi = false);
    }
  }

  Future<void> _terminer() async {
    final tache = _tacheEnCours;
    if (tache == null) return;
    setState(() => _envoi = true);
    try {
      await ref.read(actionsTachesProvider).terminerTache(tache.id);
      if (mounted) setState(() { _tacheEnCours = null; _envoi = false; });
    } catch (_) {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tachesServeuseProvider, (_, suivant) {
      if (suivant.hasValue) _verifierEcheances();
    });

    return Stack(
      children: [
        widget.child,
        if (_tacheAlerte != null)
          Positioned.fill(
            child: _EcranBlocage(
              tache: _tacheAlerte!,
              envoi: _envoi,
              onCommencer: _commencer,
            ),
          ),
        if (_tacheEnCours != null && _tacheAlerte == null)
          Positioned(
            left: 16,
            right: 16,
            bottom: MediaQuery.paddingOf(context).bottom + 16,
            child: _BandeTacheEnCours(
              tache: _tacheEnCours!,
              envoi: _envoi,
              onTerminer: _terminer,
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Écran de blocage complet
// ─────────────────────────────────────────────────────────────────────────────

class _EcranBlocage extends StatelessWidget {
  const _EcranBlocage({required this.tache, required this.envoi, required this.onCommencer});

  final TacheProgrammee tache;
  final bool envoi;
  final VoidCallback onCommencer;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Material(
        color: Colors.black.withValues(alpha: 0.85),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFF18181B),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Neon.ambre, width: 2),
                    boxShadow: [
                      BoxShadow(color: Neon.ambre.withValues(alpha: 0.4), blurRadius: 32),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          '📋',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 52),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'TÂCHE PROGRAMMÉE',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Neon.ambre,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          tache.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (tache.description != null && tache.description!.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            tache.description!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Neon.gris, fontSize: 14),
                          ),
                        ],
                        const SizedBox(height: 12),
                        const Text(
                          "C’est l’heure de réaliser votre tâche attribuée.",
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Neon.gris, fontSize: 13, height: 1.5),
                        ),
                        const SizedBox(height: 28),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(60),
                            backgroundColor: Neon.emeraude,
                            foregroundColor: Colors.black,
                            textStyle: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w900),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                          ),
                          onPressed: envoi ? null : onCommencer,
                          child: const Text('JE COMMENCE ✅'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bandeau discret « Tâche en cours »
// ─────────────────────────────────────────────────────────────────────────────

class _BandeTacheEnCours extends StatelessWidget {
  const _BandeTacheEnCours({
    required this.tache,
    required this.envoi,
    required this.onTerminer,
  });

  final TacheProgrammee tache;
  final bool envoi;
  final VoidCallback onTerminer;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      color: const Color(0xFF052E22),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            const Icon(Icons.task_alt, color: Neon.emeraude, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'En cours',
                    style: TextStyle(color: Neon.emeraude, fontSize: 11,
                        fontWeight: FontWeight.w700, letterSpacing: 0.8),
                  ),
                  Text(
                    tache.title,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: envoi ? null : onTerminer,
              style: TextButton.styleFrom(
                foregroundColor: Neon.emeraude,
                textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              child: const Text('Terminée ✓'),
            ),
          ],
        ),
      ),
    );
  }
}

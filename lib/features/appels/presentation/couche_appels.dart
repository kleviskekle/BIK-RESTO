import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/errors/failures.dart';
import '../../../core/notifications/alertes_sonores.dart';
import '../domain/appels.dart';
import 'appels_providers.dart';

final _heure = DateFormat('HH:mm');

/// Couche posée au-dessus de toute l'application :
///  * appel reçu -> grande fenêtre d'alerte « 🚨 APPEL DE : … » + sonnerie et
///    vibrations pendant 5 s, jusqu'à « J'ai vu / J'arrive 👍 » ;
///  * appel envoyé vu -> bandeau « Awa a vu ton appel ! ».
class CoucheAppels extends ConsumerStatefulWidget {
  const CoucheAppels({super.key, required this.child});

  final Widget child;

  static const dureeSonnerie = Duration(seconds: 5);

  @override
  ConsumerState<CoucheAppels> createState() => _CoucheAppelsState();
}

class _CoucheAppelsState extends ConsumerState<CoucheAppels> {
  final _dejaSonnes = <String>{};
  Timer? _finSonnerie;
  Timer? _finBandeau;
  String? _bandeau;
  bool _envoi = false;
  late final AlertesSonores _sons;

  @override
  void initState() {
    super.initState();
    _sons = ref.read(alertesSonoresProvider);
  }

  @override
  void dispose() {
    _finSonnerie?.cancel();
    _finBandeau?.cancel();
    _sons.arreterAlerte(this);
    super.dispose();
  }

  /// Nouvel appel : sonnerie répétée + vibrations pendant 5 s.
  void _sonner() {
    _sons.demarrerAlerteContinue(this, SonAlerte.appel);
    HapticFeedback.heavyImpact();
    _finSonnerie?.cancel();
    _finSonnerie = Timer(CoucheAppels.dureeSonnerie, () => _sons.arreterAlerte(this));
  }

  Future<void> _accuser(Appel appel) async {
    setState(() => _envoi = true);
    _finSonnerie?.cancel();
    _sons.arreterAlerte(this);
    try {
      await ref.read(appelsProvider.notifier).accuser(appel);
    } on Failure catch (_) {
      // L'appel reste affiché : il sera réessayé.
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recus = ref.watch(appelsProvider).valueOrNull?.recus ?? const <Appel>[];

    ref.listen(appelsProvider, (_, suivant) {
      final nouveaux = (suivant.valueOrNull?.recus ?? const <Appel>[]).where((a) => !_dejaSonnes.contains(a.id));
      if (nouveaux.isEmpty) return;
      _dejaSonnes.addAll(nouveaux.map((a) => a.id));
      _sonner();
    });
    ref.listen(confirmationAppelProvider, (_, message) {
      if (message == null) return;
      setState(() => _bandeau = message);
      _finBandeau?.cancel();
      _finBandeau = Timer(const Duration(seconds: 4), () {
        if (!mounted) return;
        setState(() => _bandeau = null);
        ref.read(confirmationAppelProvider.notifier).state = null;
      });
    });

    return Stack(
      children: [
        widget.child,
        if (recus.isNotEmpty) Positioned.fill(child: _FenetreAppel(appel: recus.first, autres: recus.length - 1, envoi: _envoi, onVu: _accuser)),
        if (_bandeau != null)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 12,
            left: 16,
            right: 16,
            child: _Bandeau(_bandeau!),
          ),
      ],
    );
  }
}

class _FenetreAppel extends StatelessWidget {
  const _FenetreAppel({required this.appel, required this.autres, required this.envoi, required this.onVu});

  final Appel appel;
  final int autres;
  final bool envoi;
  final ValueChanged<Appel> onVu;

  @override
  Widget build(BuildContext context) {
    const rouge = Color(0xFFEF4444);
    return Material(
      color: Colors.black.withValues(alpha: 0.72),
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
                  border: Border.all(color: rouge, width: 2),
                  boxShadow: [BoxShadow(color: rouge.withValues(alpha: 0.45), blurRadius: 30)],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('🚨', textAlign: TextAlign.center, style: TextStyle(fontSize: 48)),
                      const SizedBox(height: 8),
                      Text(
                        'APPEL DE : ${appel.correspondant}',
                        key: const ValueKey('titre-appel'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.3,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '« ${appel.message} »',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Color(0xFFFDE68A)),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'à ${_heure.format(appel.creeLe)}'
                        '${autres > 0 ? ' · $autres autre${autres > 1 ? 's' : ''} appel${autres > 1 ? 's' : ''} en attente' : ''}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13, color: Color(0xFFA1A1AA)),
                      ),
                      const SizedBox(height: 22),
                      FilledButton(
                        key: const ValueKey('appel-vu'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(60),
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.black,
                          textStyle: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: envoi ? null : () => onVu(appel),
                        child: const Text('J’ai vu / J’arrive 👍'),
                      ),
                    ],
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

class _Bandeau extends StatelessWidget {
  const _Bandeau(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      color: const Color(0xFF052E22),
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            const Icon(Icons.check_circle, color: Color(0xFF10B981)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message,
                  key: const ValueKey('confirmation-appel'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

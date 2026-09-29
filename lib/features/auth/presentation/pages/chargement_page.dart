import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/marque_bik.dart';
import '../controllers/session_controller.dart';

/// Écran de démarrage : ouverture de la session appareil, ou erreur + réessai.
class ChargementPage extends ConsumerWidget {
  const ChargementPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: session.hasError && !session.isLoading
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off, size: 48),
                    const SizedBox(height: 16),
                    Text(session.error.toString(), textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => ref.invalidate(sessionControllerProvider),
                      child: const Text('Réessayer'),
                    ),
                  ],
                )
              // Écran de démarrage : logo BIK Resto + signature
              : const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MarqueBik(taille: 34),
                    SizedBox(height: 36),
                    SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  ],
                ),
        ),
      ),
    );
  }
}

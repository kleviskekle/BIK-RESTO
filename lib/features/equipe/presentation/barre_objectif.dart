import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/fcfa.dart';
import 'challenge_equipe.dart';
import 'gamification_providers.dart';

/// Barre d'objectif collectif (tous les rôles) : % de l'objectif du jour,
/// message de motivation, rappel de la semaine. Rien n'est affiché si aucun
/// objectif n'est défini ou si les données sont indisponibles.
class BarreObjectif extends ConsumerWidget {
  const BarreObjectif({super.key, this.onModifier, this.compacte = false, this.marge = 16});

  /// Marge latérale (0 dans une liste déjà espacée).
  final double marge;

  /// Manager / admin : ouvre les réglages des objectifs.
  final VoidCallback? onModifier;

  /// Version réduite (écran de préparation).
  final bool compacte;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(progressionObjectifsProvider).valueOrNull;
    if (p == null || p.objectifJour <= 0) return const SizedBox.shrink();

    final couleurs = Theme.of(context).colorScheme;
    const neon = Color(0xFF10B981);
    const ambre = Color(0xFFF97316);
    final accent = p.objectifJourAtteint ? neon : ambre;

    return Padding(
      padding: EdgeInsets.fromLTRB(marge, compacte ? 6 : 10, marge, compacte ? 2 : 4),
      child: InkWell(
        // Un tap sur la barre ouvre le classement de l'équipe.
        borderRadius: BorderRadius.circular(16),
        onTap: () => ouvrirChallenge(context),
        child: Container(
        key: const ValueKey('barre-objectif'),
        padding: EdgeInsets.fromLTRB(14, compacte ? 8 : 12, 8, compacte ? 8 : 12),
        decoration: BoxDecoration(
          color: couleurs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
          boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.12), blurRadius: 14, spreadRadius: -4)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text('🎯', style: TextStyle(fontSize: 16)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${p.pourcentJour} % de l’objectif du jour',
                    key: const ValueKey('pourcent-objectif'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: couleurs.onSurface),
                  ),
                ),
                // Badge néon : CA / objectif
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: accent.withValues(alpha: 0.6)),
                  ),
                  child: Text(
                    '${Fcfa.formater(p.caJour)} / ${Fcfa.formater(p.objectifJour)}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: couleurs.onSurface),
                  ),
                ),
                if (onModifier != null)
                  IconButton(
                    tooltip: 'Objectifs & challenges',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.tune, size: 18),
                    onPressed: onModifier,
                  )
                else
                  const SizedBox(width: 6),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Stack(
                  children: [
                    Container(height: 7, color: couleurs.outlineVariant.withValues(alpha: 0.6)),
                    FractionallySizedBox(
                      widthFactor: p.partJour.clamp(0.0, 1.0),
                      child: Container(
                        height: 7,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [accent.withValues(alpha: 0.75), accent]),
                          boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.5), blurRadius: 6)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!compacte) ...[
              const SizedBox(height: 6),
              Text(
                p.message,
                key: const ValueKey('message-objectif'),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: couleurs.onSurface),
              ),
              if (p.objectifSemaine > 0)
                Text(
                  'Semaine : ${p.pourcentSemaine} % (${Fcfa.formater(p.caSemaine)} / ${Fcfa.formater(p.objectifSemaine)})',
                  style: TextStyle(fontSize: 11.5, color: couleurs.onSurfaceVariant),
                ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  p.message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: couleurs.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
}

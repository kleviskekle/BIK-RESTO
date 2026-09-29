import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/panier.dart';

/// Barre de validation flottante (détachée du bas, coins arrondis, fond
/// translucide flouté, ombre douce) : à gauche le nombre d'articles et le
/// total (touchez pour le détail), à droite « Valider » en orange ambré.
/// Le total s'anime à chaque ajout.
class BarrePanier extends StatelessWidget {
  const BarrePanier({
    super.key,
    required this.panier,
    required this.onDetail,
    required this.onValider,
  });

  final Panier panier;
  final VoidCallback onDetail;
  final VoidCallback onValider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final n = panier.nbArticles;
    final vide = panier.estVide;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: couleurs.surfaceContainerLowest.withValues(alpha: 0.86),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: couleurs.outlineVariant.withValues(alpha: 0.8)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: !vide,
                      label: vide ? null : 'Voir le détail de la commande, $n article${n > 1 ? 's' : ''}',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: vide ? null : onDetail,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                vide ? 'Touchez un produit pour l’ajouter' : '$n article${n > 1 ? 's' : ''} · Voir le détail',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant),
                              ),
                              const SizedBox(height: 2),
                              // Total animé à chaque changement
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                transitionBuilder: (enfant, animation) => FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(animation),
                                    child: enfant,
                                  ),
                                ),
                                child: FittedBox(
                                  key: ValueKey(panier.total),
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    Fcfa.formater(panier.total),
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                      color: couleurs.onSurface,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // « Valider » : grossit légèrement quand le panier se remplit
                  AnimatedScale(
                    scale: vide ? 0.94 : 1,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutBack,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(132, 52),
                        backgroundColor: Neutres.ambreFonce,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: couleurs.surfaceContainer,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        elevation: vide ? 0 : 2,
                        shadowColor: Neutres.ambre.withValues(alpha: 0.5),
                      ),
                      onPressed: vide ? null : onValider,
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Valider'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

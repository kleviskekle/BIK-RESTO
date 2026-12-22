import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/image_produit.dart';
import '../../domain/entities/produit.dart';
import 'gain_pourboire.dart';

/// Carte produit épurée : nom en haut, stock discret (point coloré), prix en
/// bas à gauche et bouton rond « + » en bas à droite. Un tap sur la carte
/// ajoute aussi une unité. Dans le panier : contour ambré et boutons − / +
/// (l'appui long retire aussi une unité). À 0, l'article sort du panier.
class TuileProduit extends StatelessWidget {
  const TuileProduit({
    super.key,
    required this.produit,
    required this.quantite,
    required this.onAjouter,
    required this.onRetirer,
  });

  final Produit produit;
  final int quantite;
  final VoidCallback onAjouter;
  final VoidCallback onRetirer;

  /// Hauteur d'une tuile dans la grille : parties fixes (marges, espacements,
  /// boutons) + textes (nom sur 2 lignes, stock, prix) selon la taille de
  /// police choisie sur l'appareil.
  static double hauteur(TextScaler echelle) => _fixe + echelle.scale(_textes);

  static const double _fixe = 14 + 14 + 6 + 8 + 6 + _cible + 4;
  static const double _textes = 40 + 16 + 22; // nom (2 lignes) + stock + prix
  static const double _cible = 44; // zone tactile des boutons ronds

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final selectionne = quantite > 0;
    final maxAtteint = produit.quantiteMax != null && quantite >= produit.quantiteMax!;
    final peutAjouter = produit.disponible && !maxAtteint;
    final sombre = theme.brightness == Brightness.dark;

    void ajouter() {
      HapticFeedback.selectionClick();
      onAjouter();
    }

    void retirer() {
      HapticFeedback.lightImpact();
      onRetirer();
    }

    final prix = Text(
      Fcfa.formater(produit.prix),
      maxLines: 1,
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: couleurs.onSurface, letterSpacing: -0.2),
    );

    return Semantics(
      label: '${produit.nom}, ${Fcfa.formater(produit.prix)}'
          '${selectionne ? ', $quantite dans la commande' : ''}',
      child: Opacity(
        opacity: produit.disponible || selectionne ? 1 : 0.45,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: selectionne
                ? Color.alphaBlend(Neutres.ambre.withValues(alpha: sombre ? 0.16 : 0.06), couleurs.surfaceContainerLowest)
                : couleurs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selectionne ? Neutres.ambre : couleurs.outlineVariant,
              width: selectionne ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: const Offset(0, 2)),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              splashColor: Neutres.ambre.withValues(alpha: 0.12),
              highlightColor: Neutres.ambre.withValues(alpha: 0.05),
              onTap: peutAjouter ? ajouter : null,
              onLongPress: selectionne ? retirer : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Nom (avec la photo de l'article s'il en a une)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (produit.imageUrl != null) ...[
                          ImageProduit(url: produit.imageUrl, activite: produit.activiteNom, taille: 40),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Text(
                            produit.nom,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color: couleurs.onSurface,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (produit.suiviStock) _Stock(produit: produit),
                    const Spacer(),
                    if (!selectionne)
                      // Prix à gauche, « + » à droite
                      Row(
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [prix, const SizedBox(width: 6), GainPourboire(prix: produit.prix, activiteId: produit.activiteId)],
                              ),
                            ),
                          ),
                          _BoutonRond(
                            icone: Icons.add,
                            tooltip: maxAtteint ? 'Stock maximum atteint' : 'Ajouter',
                            plein: true,
                            onPressed: peutAjouter ? ajouter : null,
                          ),
                        ],
                      )
                    else ...[
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [prix, const SizedBox(width: 6), GainPourboire(prix: produit.prix, activiteId: produit.activiteId)],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          _BoutonRond(
                            icone: quantite == 1 ? Icons.delete_outline : Icons.remove,
                            tooltip: quantite == 1 ? 'Retirer du panier' : 'Retirer un',
                            plein: false,
                            onPressed: retirer,
                          ),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              transitionBuilder: (enfant, animation) => ScaleTransition(
                                scale: Tween(begin: 0.6, end: 1.0).animate(
                                  CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
                                ),
                                child: enfant,
                              ),
                              child: Text(
                                '$quantite',
                                key: ValueKey(quantite),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: couleurs.onSurface,
                                ),
                              ),
                            ),
                          ),
                          _BoutonRond(
                            icone: Icons.add,
                            tooltip: maxAtteint ? 'Stock maximum atteint' : 'Ajouter un',
                            plein: true,
                            onPressed: peutAjouter ? ajouter : null,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// « • 40 en stock » : point vert (stock confortable), ambre (bas), rouge (rupture).
class _Stock extends StatelessWidget {
  const _Stock({required this.produit});

  final Produit produit;

  @override
  Widget build(BuildContext context) {
    final stock = produit.stock;
    final couleurPoint = !produit.disponible
        ? const Color(0xFFEF4444)
        : stock <= 5
            ? Neutres.ambre
            : const Color(0xFF22C55E);
    return Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: couleurPoint, shape: BoxShape.circle),
          child: const SizedBox.square(dimension: 7),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            produit.disponible ? '$stock en stock' : 'Rupture',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// Bouton rond de 36 px (zone tactile de 44 px) : ambre plein pour « + »,
/// contour discret pour « − », léger effet d'échelle à l'appui.
class _BoutonRond extends StatefulWidget {
  const _BoutonRond({required this.icone, required this.tooltip, required this.plein, required this.onPressed});

  final IconData icone;
  final String tooltip;
  final bool plein;
  final VoidCallback? onPressed;

  @override
  State<_BoutonRond> createState() => _BoutonRondState();
}

class _BoutonRondState extends State<_BoutonRond> {
  bool _appuye = false;

  void _appui(bool v) {
    if (widget.onPressed != null && v != _appuye) setState(() => _appuye = v);
  }

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final actif = widget.onPressed != null;
    final fond = widget.plein ? (actif ? Neutres.ambreFonce : couleurs.outlineVariant) : couleurs.surfaceContainerLowest;
    final encre = widget.plein ? Colors.white : couleurs.onSurface;

    return Listener(
      onPointerDown: (_) => _appui(true),
      onPointerUp: (_) => _appui(false),
      onPointerCancel: (_) => _appui(false),
      child: AnimatedScale(
        scale: _appuye ? 0.86 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: IconButton(
          tooltip: widget.tooltip,
          onPressed: widget.onPressed,
          padding: const EdgeInsets.all(4),
          constraints: const BoxConstraints.tightFor(width: TuileProduit._cible, height: TuileProduit._cible),
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            overlayColor: Colors.transparent,
          ),
          icon: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: fond,
              shape: BoxShape.circle,
              border: widget.plein ? null : Border.all(color: couleurs.outlineVariant, width: 1.5),
              boxShadow: widget.plein && actif
                  ? [BoxShadow(color: Neutres.ambre.withValues(alpha: 0.35), blurRadius: 8, offset: const Offset(0, 2))]
                  : null,
            ),
            child: Icon(widget.icone, size: 20, color: encre),
          ),
        ),
      ),
    );
  }
}

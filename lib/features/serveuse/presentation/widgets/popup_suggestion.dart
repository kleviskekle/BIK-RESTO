import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/suggestion.dart';

/// Affiche le popup plein écran de suggestion dès qu'un produit est ajouté.
/// Retourne [SuggestionResultat.rien] si l'utilisateur passe,
/// [SuggestionResultat.article] s'il ajoute l'article seul,
/// [SuggestionResultat.duo] s'il prend le combo complet.
Future<SuggestionResultat> afficherPopupSuggestion(
  BuildContext context, {
  required SuggestionProduit suggestion,
  required VoidCallback onAjouter,
  VoidCallback? onAjouterCombo,
}) async {
  final resultat = await showGeneralDialog<SuggestionResultat>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Fermer',
    barrierColor: Colors.black.withValues(alpha: 0.80),
    transitionDuration: const Duration(milliseconds: 340),
    pageBuilder: (ctx, _, __) => _DialogContenu(
      suggestion: suggestion,
      onAjouter: onAjouter,
      onAjouterCombo: onAjouterCombo,
    ),
    transitionBuilder: (_, anim, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.0, 0.10),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
  return resultat ?? SuggestionResultat.rien;
}

// ─────────────────────────────────────────────────────────────────────────────
// Corps du dialogue
// ─────────────────────────────────────────────────────────────────────────────

class _DialogContenu extends StatelessWidget {
  const _DialogContenu({
    required this.suggestion,
    required this.onAjouter,
    this.onAjouterCombo,
  });

  final SuggestionProduit suggestion;
  final VoidCallback onAjouter;
  final VoidCallback? onAjouterCombo;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, padding.top + 48, 12, padding.bottom + 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Material(
            color: Colors.transparent,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // ── Carte principale ─────────────────────────────────────
                Container(
                  decoration: BoxDecoration(
                    color: Neon.carte,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: Neon.bordure),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.65),
                        blurRadius: 44,
                        offset: const Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── Visuel produit ───────────────────────────────
                      ClipRRect(
                        borderRadius:
                            const BorderRadius.vertical(top: Radius.circular(28)),
                        child: SizedBox(
                          height: 196,
                          child: _VisuelProduit(suggestion: suggestion),
                        ),
                      ),

                      // ── Corps ────────────────────────────────────────
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _BadgeRaison(label: suggestion.raisonLabel),
                            const SizedBox(height: 10),

                            Text(
                              suggestion.nom,
                              style: const TextStyle(
                                color: Neon.texte,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                height: 1.1,
                              ),
                            ),
                            const SizedBox(height: 8),

                            Row(
                              children: [
                                _Pastille(label: suggestion.activiteNom),
                                const Spacer(),
                                Text(
                                  Fcfa.formater(suggestion.prix),
                                  style: const TextStyle(
                                    color: Neon.texte,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),

                            // ── Combo disponible ──────────────────────
                            if (suggestion.aCombo) ...[
                              const SizedBox(height: 10),
                              _BandeauCombo(suggestion: suggestion),
                            ],

                            if (suggestion.aCommission) ...[
                              const SizedBox(height: 10),
                              _BandeauCommission(suggestion: suggestion),
                            ],

                            // ── Phrase d'accroche orale ───────────────
                            const SizedBox(height: 14),
                            _PhraseAccroche(phrase: suggestion.phraseAccroche),

                            const SizedBox(height: 14),

                            // ── Boutons ───────────────────────────────
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () => Navigator.of(context)
                                        .pop(SuggestionResultat.rien),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Neon.gris,
                                      side: const BorderSide(color: Neon.bordure),
                                      shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(14)),
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                    ),
                                    child: const Text('Passer'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: FilledButton.icon(
                                    onPressed: () {
                                      onAjouter();
                                      Navigator.of(context)
                                          .pop(SuggestionResultat.article);
                                    },
                                    style: FilledButton.styleFrom(
                                      backgroundColor: Neon.ambre,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(14)),
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      textStyle: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                    icon: const Icon(
                                        Icons.add_shopping_cart_rounded,
                                        size: 18),
                                    label: const Text('Ajouter à la commande'),
                                  ),
                                ),
                              ],
                            ),

                            // ── Bouton duo (si combo disponible) ──────
                            if (suggestion.aCombo && onAjouterCombo != null) ...[
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: () {
                                    onAjouter();
                                    onAjouterCombo!();
                                    Navigator.of(context)
                                        .pop(SuggestionResultat.duo);
                                  },
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Neon.emeraude,
                                    side: BorderSide(
                                        color: Neon.emeraude.withValues(alpha: 0.5)),
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14)),
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 12),
                                  ),
                                  icon: const Icon(Icons.shopping_bag_outlined,
                                      size: 16),
                                  label: Text(
                                    'Prendre le duo — ${Fcfa.formater(suggestion.prix + (suggestion.comboItem?.prix ?? 0))}',
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Bouton fermer ────────────────────────────────────────
                Positioned(
                  top: 10,
                  right: 10,
                  child: Material(
                    color: Colors.transparent,
                    child: Ink(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.38),
                        shape: BoxShape.circle,
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => Navigator.of(context).pop(SuggestionResultat.rien),
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(Icons.close_rounded,
                              size: 18, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Visuel : image réseau ou affiche auto-générée selon la catégorie
// ─────────────────────────────────────────────────────────────────────────────

class _VisuelProduit extends StatelessWidget {
  const _VisuelProduit({required this.suggestion});
  final SuggestionProduit suggestion;

  @override
  Widget build(BuildContext context) {
    final url = suggestion.imageUrl;
    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        width: double.infinity,
        errorBuilder: (_, __, ___) =>
            _AfficheGeneree(activiteNom: suggestion.activiteNom),
        loadingBuilder: (_, child, progress) => progress == null
            ? child
            : _AfficheGeneree(activiteNom: suggestion.activiteNom),
      );
    }
    return _AfficheGeneree(activiteNom: suggestion.activiteNom);
  }
}

class _AfficheGeneree extends StatelessWidget {
  const _AfficheGeneree({required this.activiteNom});
  final String activiteNom;

  @override
  Widget build(BuildContext context) {
    final config = _config(activiteNom.toLowerCase());
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: config.couleurs,
        ),
      ),
      child: SizedBox.expand(
        child: Stack(
          children: [
            Positioned(
              right: -24, top: -24,
              child: Container(
                width: 160, height: 160,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
              ),
            ),
            Positioned(
              left: -32, bottom: -48,
              child: Container(
                width: 200, height: 200,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.05),
                ),
              ),
            ),
            Positioned(
              right: 32, bottom: -12,
              child: Container(
                width: 72, height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.07),
                ),
              ),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(config.icone, size: 72,
                      color: Colors.white.withValues(alpha: 0.92)),
                  const SizedBox(height: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      activiteNom.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.0,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static _Config _config(String nom) {
    bool a(List<String> mots) => mots.any(nom.contains);
    if (a(['boisson', 'bière', 'bier', 'bar', 'soda', 'jus', 'eau', 'drink', 'limonade'])) {
      return const _Config(Icons.local_bar_rounded,
          [Color(0xFF0891B2), Color(0xFF0369A1)]);
    }
    if (a(['café', 'coffee', 'thé', 'tea', 'cappuccino', 'espresso'])) {
      return const _Config(Icons.coffee_rounded,
          [Color(0xFF92400E), Color(0xFF78350F)]);
    }
    if (a(['glace', 'dessert', 'sucre', 'gâteau', 'cake', 'pâtisserie', 'yaourt'])) {
      return const _Config(Icons.icecream_rounded,
          [Color(0xFFDB2777), Color(0xFFA21CAF)]);
    }
    if (a(['marché', 'market', 'épicerie', 'boutique', 'mini', 'supérette'])) {
      return const _Config(Icons.storefront_rounded,
          [Color(0xFF059669), Color(0xFF047857)]);
    }
    if (a(['brochette', 'grill', 'brochet', 'grillade'])) {
      return const _Config(Icons.outdoor_grill_rounded,
          [Color(0xFFDC2626), Color(0xFF9A3412)]);
    }
    return const _Config(Icons.restaurant_rounded,
        [Color(0xFFEA580C), Color(0xFFB45309)]);
  }
}

class _Config {
  const _Config(this.icone, this.couleurs);
  final IconData icone;
  final List<Color> couleurs;
}

// ─────────────────────────────────────────────────────────────────────────────
// Sous-composants visuels
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// Phrase d'accroche orale pour la serveuse
// ─────────────────────────────────────────────────────────────────────────────

class _PhraseAccroche extends StatelessWidget {
  const _PhraseAccroche({required this.phrase});
  final String phrase;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Neon.bordure),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.mic_rounded, size: 16, color: Neon.gris),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              phrase,
              style: const TextStyle(
                color: Neon.texte,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                fontStyle: FontStyle.italic,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bandeau combo
// ─────────────────────────────────────────────────────────────────────────────

class _BandeauCombo extends StatelessWidget {
  const _BandeauCombo({required this.suggestion});
  final SuggestionProduit suggestion;

  @override
  Widget build(BuildContext context) {
    final combo = suggestion.comboItem!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: Neon.ambre.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Neon.ambre.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          const Icon(Icons.link_rounded, size: 16, color: Neon.ambre),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Duo disponible : ${combo.nom} (${Fcfa.formater(combo.prix)})',
              style: const TextStyle(
                color: Neon.ambre,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BadgeRaison extends StatelessWidget {
  const _BadgeRaison({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Neon.ambre.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Neon.ambre.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.auto_awesome_rounded, size: 12, color: Neon.ambre),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Neon.ambre,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Pastille extends StatelessWidget {
  const _Pastille({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Neon.bordure),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Neon.gris,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _BandeauCommission extends StatelessWidget {
  const _BandeauCommission({required this.suggestion});
  final SuggestionProduit suggestion;

  String get _texte {
    final buf = StringBuffer();
    final pct = suggestion.commissionPercent;
    final montant = suggestion.commissionEffective;
    if (pct > 0) {
      final s = pct == pct.roundToDouble()
          ? pct.toInt().toString()
          : pct.toStringAsFixed(1);
      buf.write('+$s %');
    }
    if (montant > 0) {
      if (buf.isNotEmpty) buf.write('  ·  ');
      buf.write('+${Fcfa.formater(montant)}');
    }
    buf.write(' de commission sur cet article');
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Neon.emeraude.withValues(alpha: 0.14),
            Neon.emeraude.withValues(alpha: 0.04),
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Neon.emeraude.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          const Icon(Icons.savings_rounded, color: Neon.emeraude, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _texte,
              style: const TextStyle(
                color: Neon.emeraude,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

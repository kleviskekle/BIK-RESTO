import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/suggestion.dart';
import '../../domain/services/accroche_orale.dart';

/// Affiche le popup plein écran de suggestion quand la serveuse valide la
/// commande. [gainPourboire] / [gainPourboireMenu] : pourboire que rapporte
/// l'article seul / le menu complet à la serveuse, affiché « +15 F pour vous ».
/// Retourne [SuggestionResultat.rien] si l'utilisateur passe,
/// [SuggestionResultat.article] s'il ajoute l'article seul,
/// [SuggestionResultat.duo] s'il prend le combo complet.
Future<SuggestionResultat> afficherPopupSuggestion(
  BuildContext context, {
  required SuggestionProduit suggestion,
  required VoidCallback onAjouter,
  VoidCallback? onAjouterCombo,
  int gainPourboire = 0,
  int gainPourboireMenu = 0,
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
      gainPourboire: gainPourboire,
      gainPourboireMenu: gainPourboireMenu,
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
    this.gainPourboire = 0,
    this.gainPourboireMenu = 0,
  });

  final SuggestionProduit suggestion;
  final VoidCallback onAjouter;
  final VoidCallback? onAjouterCombo;
  final int gainPourboire;
  final int gainPourboireMenu;

  bool get _menu => suggestion.combo != null && onAjouterCombo != null;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final combo = suggestion.combo;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, padding.top + 24, 12, padding.bottom + 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Material(
            color: Colors.transparent,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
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
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── Visuel produit ───────────────────────────────
                        ClipRRect(
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                          child: SizedBox(
                            height: _menu ? 132 : 172,
                            child: _VisuelProduit(suggestion: suggestion),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(child: _BadgeRaison(label: suggestion.raisonLabel)),
                                  if (suggestion.tauxConversionPercent >= 15) ...[
                                    const SizedBox(width: 6),
                                    _BadgeSucces(taux: combo?.tauxConversionPercent ??
                                        suggestion.tauxConversionPercent),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _menu ? 'PROPOSER CE MENU AU CLIENT' : 'PROPOSER CET ARTICLE AU CLIENT',
                                style: TextStyle(
                                  color: Neon.gris,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              const SizedBox(height: 6),
                              if (_menu)
                                _CompositionMenu(suggestion: suggestion)
                              else ...[
                                Text(
                                  suggestion.nom,
                                  style: TextStyle(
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
                                      style: TextStyle(
                                        color: Neon.texte,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ],

                              // ── Phrase d'accroche orale ───────────────
                              const SizedBox(height: 14),
                              _PhraseAccroche(phrase: suggestion.phraseAccroche),

                              // ── Gain serveuse (pourboire + commission) + valeur client ───
                              if (suggestion.aCommission || _menu || gainPourboire > 0) ...[
                                const SizedBox(height: 12),
                                _GainsDuo(
                                  suggestion: suggestion,
                                  menu: _menu,
                                  pourboire: _menu ? gainPourboireMenu : gainPourboire,
                                ),
                              ],

                              const SizedBox(height: 16),
                              if (_menu) ...[
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    onPressed: () {
                                      onAjouter();
                                      onAjouterCombo!();
                                      Navigator.of(context).pop(SuggestionResultat.duo);
                                    },
                                    style: FilledButton.styleFrom(
                                      backgroundColor: Neon.ambre,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                      padding: const EdgeInsets.symmetric(vertical: 15),
                                      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                    ),
                                    icon: const Icon(Icons.restaurant_menu_rounded, size: 18),
                                    label: Text('Ajouter le menu — +${Fcfa.formater(combo!.prixTotal)}'),
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => Navigator.of(context).pop(SuggestionResultat.rien),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Neon.gris,
                                        side: BorderSide(color: Neon.bordure),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                        padding: const EdgeInsets.symmetric(vertical: 14),
                                      ),
                                      child: const Text('Le client refuse'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    flex: _menu ? 1 : 2,
                                    child: _menu
                                        ? OutlinedButton(
                                            onPressed: () {
                                              onAjouter();
                                              Navigator.of(context).pop(SuggestionResultat.article);
                                            },
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Neon.ambre,
                                              side: BorderSide(color: Neon.ambre.withValues(alpha: 0.5)),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                              padding: const EdgeInsets.symmetric(vertical: 14),
                                            ),
                                            child: Text(
                                              'Seulement ${AccrocheOrale.nomLisible(suggestion.nom)}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          )
                                        : FilledButton.icon(
                                            onPressed: () {
                                              onAjouter();
                                              Navigator.of(context).pop(SuggestionResultat.article);
                                            },
                                            style: FilledButton.styleFrom(
                                              backgroundColor: Neon.ambre,
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                              padding: const EdgeInsets.symmetric(vertical: 14),
                                              textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                            ),
                                            icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                                            label: const Text('Le client accepte'),
                                          ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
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
                          child: Icon(Icons.close_rounded, size: 18, color: Colors.white),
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
// Composition du menu (plat déjà commandé + articles proposés)
// ─────────────────────────────────────────────────────────────────────────────

class _CompositionMenu extends StatelessWidget {
  const _CompositionMenu({required this.suggestion});
  final SuggestionProduit suggestion;

  @override
  Widget build(BuildContext context) {
    final combo = suggestion.combo!;
    Widget ligne(IconData icone, String nom, String prix, {bool acquis = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Icon(icone, size: 18, color: acquis ? Neon.gris : Neon.ambre),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  nom,
                  style: TextStyle(
                    color: acquis ? Neon.gris : Neon.texte,
                    fontSize: acquis ? 13 : 17,
                    fontWeight: acquis ? FontWeight.w500 : FontWeight.w800,
                  ),
                ),
              ),
              Text(prix,
                  style: TextStyle(
                    color: acquis ? Neon.gris : Neon.texte,
                    fontSize: acquis ? 12 : 15,
                    fontWeight: FontWeight.w700,
                  )),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (suggestion.declencheurNom != null)
          ligne(Icons.check_circle_outline, suggestion.declencheurNom!, 'déjà commandé', acquis: true),
        for (final i in combo.items)
          ligne(_icone(i.famille), '+ ${i.nom}', Fcfa.formater(i.prix)),
      ],
    );
  }

  static IconData _icone(FamilleArticle f) => switch (f) {
        FamilleArticle.boisson => Icons.local_bar_rounded,
        FamilleArticle.accompagnement => Icons.rice_bowl_rounded,
        FamilleArticle.dessert => Icons.icecream_rounded,
        _ => Icons.restaurant_rounded,
      };
}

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
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: Neon.ambre.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Neon.ambre.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.record_voice_over_rounded, size: 15, color: Neon.ambre),
              SizedBox(width: 6),
              Text(
                'À DIRE AU CLIENT',
                style: TextStyle(
                  color: Neon.ambre,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '« $phrase »',
            style: TextStyle(
              color: Neon.texte,
              fontSize: 16,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Commission de la serveuse + valeur ajoutée pour le client (sans remise)
// ─────────────────────────────────────────────────────────────────────────────

class _GainsDuo extends StatelessWidget {
  const _GainsDuo({required this.suggestion, required this.menu, this.pourboire = 0});
  final SuggestionProduit suggestion;
  final bool menu;

  /// Pourboire de la serveuse sur ces produits (0 si elle n'y a pas droit).
  final int pourboire;

  @override
  Widget build(BuildContext context) {
    final combo = suggestion.combo;
    final commission = menu && combo != null ? combo.commissionFcfa : suggestion.commissionEffective;
    final pourVous = commission + pourboire;
    final String clientTitre;
    final String clientValeur;
    if (menu && combo != null) {
      clientTitre = 'Pour le client';
      clientValeur = combo.repasComplet ? 'Repas complet' : 'Duo complet';
    } else {
      clientTitre = 'Pour le client';
      clientValeur = switch (suggestion.famille) {
        FamilleArticle.boisson => 'Boisson fraîche',
        FamilleArticle.accompagnement => 'Plat plus complet',
        FamilleArticle.dessert => 'Fin de repas',
        _ => 'Bien assorti',
      };
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pourVous > 0)
            Expanded(
              child: _TuileGain(
                icone: Icons.savings_rounded,
                couleur: Neon.emeraude,
                titre: 'Pour vous',
                valeur: '+${Fcfa.formater(pourVous)}',
                note: switch ((pourboire > 0, commission > 0)) {
                  (true, true) => 'pourboire + commission, à l\'encaissement',
                  (true, false) => 'pourboire, à l\'encaissement',
                  _ => 'commission, à l\'encaissement',
                },
              ),
            ),
          if (pourVous > 0) const SizedBox(width: 8),
          Expanded(
            child: _TuileGain(
              icone: Icons.favorite_rounded,
              couleur: Neon.ambre,
              titre: clientTitre,
              valeur: clientValeur,
            ),
          ),
        ],
      ),
    );
  }
}

class _TuileGain extends StatelessWidget {
  const _TuileGain({
    required this.icone,
    required this.couleur,
    required this.titre,
    required this.valeur,
    this.note,
  });

  final IconData icone;
  final Color couleur;
  final String titre;
  final String valeur;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: couleur.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, size: 14, color: couleur),
              const SizedBox(width: 5),
              Flexible(
                child: Text(titre,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: couleur, fontSize: 11, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(valeur, style: TextStyle(color: couleur, fontSize: 17, fontWeight: FontWeight.w800)),
          if (note != null)
            Text(note!, style: TextStyle(color: Neon.gris, fontSize: 10)),
        ],
      ),
    );
  }
}

class _BadgeSucces extends StatelessWidget {
  const _BadgeSucces({required this.taux});
  final int taux;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Neon.emeraude.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '$taux % de oui',
        style: const TextStyle(color: Neon.emeraude, fontSize: 11, fontWeight: FontWeight.w700),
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
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Neon.ambre, fontSize: 12, fontWeight: FontWeight.w600),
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
        style: TextStyle(
          color: Neon.gris,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

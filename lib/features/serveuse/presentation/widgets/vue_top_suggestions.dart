import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../manager/domain/entities/suggestion_manager_entities.dart';
import '../../../manager/presentation/controllers/manager_providers.dart';

/// Classement des produits à fort taux — serveuse (avec bouton "Ajouter")
/// et manager (lecture seule).
///
/// [onAjouter] : callback avec le produitId ; null = vue lecture seule.
class VueTopSuggestions extends ConsumerWidget {
  const VueTopSuggestions({super.key, this.onAjouter});

  final void Function(String produitId)? onAjouter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(topProduitsSuggestionsProvider);
    return etat.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => _Erreur(
        message: '$e',
        onRetry: () => ref.invalidate(topProduitsSuggestionsProvider),
      ),
      data: (liste) => _Contenu(liste: liste, onAjouter: onAjouter),
    );
  }
}

class _Contenu extends ConsumerWidget {
  const _Contenu({required this.liste, required this.onAjouter});

  final List<TopProduitSuggestion> liste;
  final void Function(String produitId)? onAjouter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final critere = ref.watch(critereTopProduitsProvider);

    if (liste.isEmpty) {
      return Column(
        children: [
          _Chips(critere: critere),
          const Expanded(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.psychology_outlined, size: 56, color: Neon.gris),
                    SizedBox(height: 16),
                    Text(
                      'Aucune donnée sur 30 jours',
                      style: TextStyle(
                          color: Neon.gris, fontSize: 15, fontWeight: FontWeight.w500),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Les données apparaîtront ici\naprès les premières suggestions.',
                      style: TextStyle(color: Neon.gris, fontSize: 13),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        _Chips(critere: critere),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(topProduitsSuggestionsProvider.future),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: liste.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, color: Neon.bordure, indent: 56),
              itemBuilder: (_, i) => _CarteProduit(
                rang: i + 1,
                produit: liste[i],
                onAjouter: onAjouter,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── Chips filtre ─────────────────────────────────────────────────────────────

class _Chips extends ConsumerWidget {
  const _Chips({required this.critere});
  final String critere;

  static const _criteres = [
    ('conversion', 'Meilleure conversion'),
    ('commission',  'Top commission'),
    ('ventes',      'Plus vendus'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          for (final (val, libelle) in _criteres)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                showCheckmark: false,
                label: Text(libelle),
                selected: critere == val,
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  ref.read(critereTopProduitsProvider.notifier).state = val;
                },
              ),
            ),
        ],
      ),
    );
  }
}

// ── Carte produit ─────────────────────────────────────────────────────────────

class _CarteProduit extends StatelessWidget {
  const _CarteProduit({
    required this.rang,
    required this.produit,
    required this.onAjouter,
  });

  final int rang;
  final TopProduitSuggestion produit;
  final void Function(String produitId)? onAjouter;

  static Color _couleurMedaille(int rang) => switch (rang) {
        1 => const Color(0xFFFFD700),
        2 => const Color(0xFFC0C0C0),
        3 => const Color(0xFFCD7F32),
        _ => Neon.gris,
      };

  @override
  Widget build(BuildContext context) {
    final medaille = _couleurMedaille(rang);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Rang ─────────────────────────────────────────────────────
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: medaille.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                '$rang',
                style: TextStyle(
                    color: medaille, fontSize: 13, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // ── Info produit ─────────────────────────────────────────────
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        produit.nom,
                        style: const TextStyle(
                            color: Neon.texte,
                            fontSize: 14,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      Fcfa.formater(produit.prix),
                      style: const TextStyle(
                          color: Neon.gris, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                // ── Badges ─────────────────────────────────────────────
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _Badge(
                      label: produit.activiteNom,
                      fond: Neon.carteHaute,
                      texte: Neon.gris,
                    ),
                    if (produit.nbAffiches > 0)
                      _Badge(
                        label: '${produit.tauxConversionPercent} % conv.',
                        icone: Icons.trending_up,
                        fond: produit.tauxConversionPercent >= 20
                            ? Neon.emeraude.withValues(alpha: 0.14)
                            : Neon.ambre.withValues(alpha: 0.14),
                        texte: produit.tauxConversionPercent >= 20
                            ? Neon.emeraude
                            : Neon.ambre,
                      ),
                    if (produit.aCommission)
                      _Badge(
                        label: '+ ${Fcfa.formater(produit.commissionMoyCfa)} / vente',
                        icone: Icons.star_rounded,
                        fond: Neon.emeraude.withValues(alpha: 0.12),
                        texte: Neon.emeraude,
                      ),
                    _Badge(
                      label: '${produit.nbAcceptes} vente${produit.nbAcceptes > 1 ? 's' : ''} / 30j',
                      icone: Icons.check_circle_outline,
                      fond: Neon.carteHaute,
                      texte: Neon.gris,
                    ),
                  ],
                ),
                // ── Phrase d'accroche ───────────────────────────────────
                if (produit.accroche.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.format_quote, size: 14, color: Neon.gris),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          produit.accroche,
                          style: const TextStyle(
                              color: Neon.gris, fontSize: 12, fontStyle: FontStyle.italic),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          // ── Bouton Ajouter (serveuse seulement) ──────────────────────
          if (onAjouter != null) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 36,
              height: 36,
              child: IconButton(
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  backgroundColor: Neon.emeraude.withValues(alpha: 0.14),
                  foregroundColor: Neon.emeraude,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.add, size: 20),
                tooltip: 'Ajouter au panier',
                onPressed: () {
                  HapticFeedback.selectionClick();
                  onAjouter!(produit.produitId);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Badge ─────────────────────────────────────────────────────────────────────

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.fond, required this.texte, this.icone});

  final String label;
  final Color fond;
  final Color texte;
  final IconData? icone;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icone != null) ...[
              Icon(icone, size: 11, color: texte),
              const SizedBox(width: 3),
            ],
            Text(
              label,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: texte),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Erreur ────────────────────────────────────────────────────────────────────

class _Erreur extends StatelessWidget {
  const _Erreur({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Neon.crimson, size: 48),
            const SizedBox(height: 12),
            Text(message,
                style: const TextStyle(color: Neon.gris),
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../controllers/pourboire_providers.dart';
import '../controllers/prise_commande_providers.dart';

const _vert = Color(0xFF047857);
const _vertFond = Color(0xFFECFDF5);
const _ambreTexte = Color(0xFFC2410C);
const _ambreFond = Color(0xFFFFF7ED);
const _violetTexte = Color(0xFF6D28D9);
const _violetFond = Color(0xFFF5F3FF);

/// Carte KPI « Mes ventes du jour » : total en grand, badges « Encaissé »
/// (vert) et « À encaisser » (ambre), mini-barre de répartition. Mise à jour
/// en temps réel (envoi d'une commande, encaissement).
class BandeauMesVentes extends ConsumerWidget {
  const BandeauMesVentes({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final couleurs = Theme.of(context).colorScheme;
    final ventes = ref.watch(mesVentesProvider);
    final total = ventes?.total ?? 0;
    final encaisse = ventes?.encaisse ?? 0;
    final aEncaisser = ventes?.aEncaisser ?? 0;
    // Pourboire du jour (montant fixe par produit vendu, crédité à l'encaissement)
    final pourboireJour =
        ref.watch(pourboireProvider.select((e) => e.valueOrNull?.jourFcfa ?? 0));
    // Répartition de l'argent dû : déjà encaissé / encore à récupérer à table.
    final part = encaisse + aEncaisser == 0 ? 0.0 : encaisse / (encaisse + aEncaisser);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: couleurs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: couleurs.outlineVariant),
          boxShadow: AppTheme.ombreCarte,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ref.watch(fenetreCommandesProvider).titreVentes,
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w500, color: couleurs.onSurfaceVariant),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: ventes == null
                                  ? Text('…', style: _styleTotal(couleurs))
                                  : _MontantAnime(total, style: _styleTotal(couleurs)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _Badge('Encaissé', encaisse, fond: _vertFond, texte: _vert),
                            if (aEncaisser > 0) ...[
                              const SizedBox(height: 4),
                              _Badge('À encaisser', aEncaisser, fond: _ambreFond, texte: _ambreTexte),
                            ],
                            if (pourboireJour > 0) ...[
                              const SizedBox(height: 4),
                              _Badge('Pourboire', pourboireJour, fond: _violetFond, texte: _violetTexte),
                            ],
                          ],
                        ),
                      ),
                      if (onTap != null) Icon(Icons.chevron_right, color: couleurs.onSurfaceVariant),
                    ],
                  ),
                  if (encaisse + aEncaisser > 0) ...[
                    const SizedBox(height: 10),
                    // Mini-barre de répartition encaissé / à encaisser
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: SizedBox(
                        height: 5,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(end: part),
                          duration: const Duration(milliseconds: 600),
                          curve: Curves.easeOutCubic,
                          builder: (_, v, __) => LinearProgressIndicator(
                            value: v,
                            color: const Color(0xFF10B981),
                            backgroundColor: Neutres.ambre.withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static TextStyle _styleTotal(ColorScheme c) =>
      TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.onSurface);
}

/// Badge « Encaissé 7 500 FCFA » avec point de couleur.
class _Badge extends StatelessWidget {
  const _Badge(this.libelle, this.montant, {required this.fond, required this.texte});

  final String libelle;
  final int montant;
  final Color fond;
  final Color texte;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: fond, borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '$libelle ${Fcfa.formater(montant)}',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: texte),
          ),
        ),
      ),
    );
  }
}

/// Montant qui défile jusqu'à sa nouvelle valeur.
class _MontantAnime extends StatelessWidget {
  const _MontantAnime(this.montant, {this.style});

  final int montant;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: montant.toDouble()),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (_, valeur, __) => Text(Fcfa.formater(valeur), style: style),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../core/utils/dates.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/admin_entities.dart';

/// Histogramme d'une seule série (montant par jour), une seule teinte.
/// Marques fines à bout arrondi, 2 px d'espace, infobulle par barre,
/// libellés en couleur de texte, grille discrète.
class BarresJours extends StatelessWidget {
  const BarresJours({
    super.key,
    required this.points,
    this.hauteur = 180,
    this.libelleSerie = 'Chiffre d’affaires',
    this.etiquettesSemaine = false,
  });

  final List<PointJour> points;
  final double hauteur;
  final String libelleSerie;

  /// Libellés « lun. 29 » sous chaque barre (séries courtes).
  final bool etiquettesSemaine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final max = points.fold<int>(0, (m, p) => p.montant > m ? p.montant : m);
    final texteDiscret = theme.textTheme.labelSmall?.copyWith(color: couleurs.onSurfaceVariant);

    if (points.isEmpty) return const SizedBox.shrink();

    return Semantics(
      label: '$libelleSerie par jour, maximum ${Fcfa.formater(max)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text('max ${Fcfa.formater(max)}', style: texteDiscret),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: hauteur,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: couleurs.outlineVariant)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final p in points)
                    Expanded(
                      child: Tooltip(
                        message: '${Dates.complet(p.jour)} : ${Fcfa.formater(p.montant)}',
                        child: Container(
                          // Zone de survol sur toute la hauteur, plus grande que la barre
                          color: Colors.transparent,
                          alignment: Alignment.bottomCenter,
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: FractionallySizedBox(
                            heightFactor: max == 0 ? 0 : (p.montant / max).clamp(0.0, 1.0),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 2),
                              decoration: BoxDecoration(
                                color: couleurs.primary,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          if (etiquettesSemaine)
            Row(
              children: [
                for (final p in points)
                  Expanded(
                    child: Text(Dates.jourSemaine(p.jour), textAlign: TextAlign.center, style: texteDiscret),
                  ),
              ],
            )
          else
            Row(
              children: [
                Text(Dates.jourMois(points.first.jour), style: texteDiscret),
                const Spacer(),
                Text(Dates.jourMois(points.last.jour), style: texteDiscret),
              ],
            ),
        ],
      ),
    );
  }
}

/// Évolution en % avec flèche + texte (jamais la couleur seule).
class EtiquetteEvolution extends StatelessWidget {
  const EtiquetteEvolution(this.pct, {super.key});

  final int? pct;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (pct == null) {
      return Text('— pas de comparaison', style: theme.textTheme.bodySmall);
    }
    final p = pct!;
    final (icone, couleur) = p > 0
        ? (Icons.trending_up, Colors.green.shade700)
        : p < 0
            ? (Icons.trending_down, theme.colorScheme.error)
            : (Icons.trending_flat, theme.colorScheme.onSurfaceVariant);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, size: 16, color: couleur),
        const SizedBox(width: 4),
        Text('${p > 0 ? '+' : ''}$p %', style: TextStyle(color: couleur, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

/// Tuile d'indicateur réutilisée par les vues admin.
class TuileChiffre extends StatelessWidget {
  const TuileChiffre({
    super.key,
    required this.titre,
    required this.valeur,
    this.detail,
    this.principal = false,
  });

  final String titre;
  final String valeur;
  final Widget? detail;
  final bool principal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 210,
      child: Card(
        margin: EdgeInsets.zero,
        color: principal ? theme.colorScheme.primaryContainer : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titre, style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  valeur,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (detail != null) ...[const SizedBox(height: 2), detail!],
            ],
          ),
        ),
      ),
    );
  }
}

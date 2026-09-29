import 'package:flutter/material.dart';

import '../../domain/entities/commande_cuisine.dart';

/// Vue synthétique du brochettier : pièces à cuire par article, en très
/// grand (ex. « 10 Saucisses · 4 Pintades · 8 Ailes »), toutes commandes
/// confondues.
class SyntheseGrill extends StatelessWidget {
  const SyntheseGrill({super.key, required this.commandes});

  final List<CommandeCuisine> commandes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final pieces = PiecesACuire.depuis(commandes);
    final total = pieces.fold<int>(0, (s, p) => s + p.quantite);

    return Container(
      width: double.infinity,
      color: couleurs.surfaceContainerLowest,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.local_fire_department, color: couleurs.secondary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'À cuire : $total pièce${total > 1 ? 's' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800, color: couleurs.onSurface),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (pieces.isEmpty)
            Text('Rien à cuire pour le moment.', style: theme.textTheme.titleMedium)
          else
            SizedBox(
              height: 128,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: pieces.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) => _TuilePiece(pieces[i]),
              ),
            ),
        ],
      ),
    );
  }
}

class _TuilePiece extends StatelessWidget {
  const _TuilePiece(this.p);

  final PiecesACuire p;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    return Semantics(
      label: '${p.quantite} ${p.produit} à cuire, dont ${p.enCuisson} sur le feu',
      child: Container(
        width: 150,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: couleurs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 6, color: couleurs.primary), // liseré rouge brique
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${p.quantite}',
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: couleurs.secondary,
                          height: 1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      p.produit,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700, color: couleurs.onSurface),
                    ),
                    if (p.enCuisson > 0)
                      Text(
                        'dont ${p.enCuisson} sur le feu',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: couleurs.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

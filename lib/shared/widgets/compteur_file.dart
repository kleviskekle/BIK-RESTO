import 'package:flutter/material.dart';

/// Compteur de file d'attente des écrans bloquants :
/// « Commande 2 sur 3 » + badge « 2 en attente » (commande affichée comprise).
class CompteurFile extends StatelessWidget {
  const CompteurFile({
    super.key,
    required this.position,
    required this.total,
    required this.enAttente,
    required this.couleur,
    this.libelleAttente = 'en attente',
  });

  /// Suffixe du badge : « 3 en attente », « 3 à accepter »...
  final String libelleAttente;

  /// Rang de la commande affichée (à partir de 1).
  final int position;
  final int total;

  /// Commandes restant à traiter, commande affichée comprise.
  final int enAttente;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: 'Commande $position sur $total, $enAttente $libelleAttente',
      excludeSemantics: true,
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 6,
        children: [
          Text(
            'Commande $position sur $total',
            key: const ValueKey('compteur-file'),
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          DecoratedBox(
            decoration: BoxDecoration(color: couleur, borderRadius: BorderRadius.circular(999)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: Text(
                '$enAttente $libelleAttente',
                key: const ValueKey('badge-file'),
                style: theme.textTheme.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

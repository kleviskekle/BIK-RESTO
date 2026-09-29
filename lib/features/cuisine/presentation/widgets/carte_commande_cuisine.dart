import 'package:flutter/material.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/commande_cuisine.dart';

/// Ticket de cuisine lisible de loin : numéro en grand, chronomètre coloré
/// (vert < 10 min, orange < 20 min, rouge au-delà, avec icône et libellé),
/// articles en grosse typographie, action principale pleine largeur.
class CarteCommandeCuisine extends StatelessWidget {
  const CarteCommandeCuisine({
    super.key,
    required this.commande,
    required this.postes,
    required this.maintenant,
    required this.onAction,
    required this.onReculer,
    required this.onLigne,
    this.lectureSeule = false,
  });

  final CommandeCuisine commande;
  final Set<String> postes;
  final DateTime maintenant;
  final VoidCallback onAction;
  final VoidCallback onReculer;
  final ValueChanged<LigneCuisine> onLigne;

  /// Supervision (manager / admin) : aucune action, prix et total affichés.
  final bool lectureSeule;

  static const _objectifMinutes = 20;

  /// Total de la commande (serveur), à défaut somme des lignes connues.
  int? get _total {
    if (commande.total != null) return commande.total;
    final montants = commande.lignes.map((l) => l.montant);
    return montants.any((m) => m == null) ? null : montants.fold<int>(0, (s, m) => s + m!);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final c = commande;
    final lignes = c.lignesDuPoste(postes);
    final autres = c.lignes.length - lignes.length;
    final etape = c.etapePour(postes);
    final minutes = maintenant.difference(c.creeLe).inMinutes.clamp(0, 999);
    final pret = etape == StatutCuisine.prete;

    final (couleurTemps, iconeTemps, etatTemps) = pret
        ? (couleurs.outline, Icons.check, 'prête')
        : minutes < 10
            ? (CouleursEtat.ok(context), Icons.timer_outlined, 'dans les temps')
            : minutes < _objectifMinutes
                ? (CouleursEtat.attention(context), Icons.timer, 'à surveiller')
                : (CouleursEtat.retard(context), Icons.warning_amber, 'en retard');

    final table = c.numTable?.trim() ?? '';
    final contexte = [
      c.type == TypeCommande.surPlace ? (table.isEmpty ? 'Sur place' : 'Table $table') : 'À emporter',
      if (c.serveuse != null) c.serveuse!,
    ].join(' · ');
    final plusieursPostes = lignes.map((l) => l.activiteId).toSet().length > 1;

    final (libelle, icone, actif) = switch (etape) {
      StatutCuisine.enAttente => ('Démarrer la cuisson', Icons.local_fire_department, true),
      StatutCuisine.enPreparation => ('Prête', Icons.check, true),
      // Jamais affiché : une commande prête part dans l'historique (lecture seule).
      StatutCuisine.prete => ('Terminée', Icons.check, false),
    };

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: couleurTemps, width: pret ? 1 : 3),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  c.numero == null ? '–' : 'N°${c.numero}',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                    color: couleurs.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    contexte,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(color: couleurs.onSurfaceVariant),
                  ),
                ),
                if (!lectureSeule)
                  PopupMenuButton<String>(
                    tooltip: 'Plus',
                    enabled: etape != StatutCuisine.enAttente,
                    onSelected: (_) => onReculer(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'reculer', child: Text('Revenir à l’étape précédente')),
                    ],
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
            // Chronomètre : icône + minutes + état en texte, barre de progression
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 2, bottom: 6),
              child: Row(
                children: [
                  Icon(iconeTemps, color: couleurTemps, size: 22),
                  const SizedBox(width: 6),
                  Text(
                    '$minutes min',
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800, color: couleurTemps),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      etatTemps,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: couleurs.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pret ? 1 : (minutes / _objectifMinutes).clamp(0.0, 1.0),
                        minHeight: 8,
                        color: couleurTemps,
                        backgroundColor: couleurs.surfaceContainerHighest,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (final l in lignes)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: lectureSeule ? null : () => onLigne(l),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        l.statut == StatutCuisine.prete ? Icons.check_circle : Icons.radio_button_unchecked,
                        size: 30,
                        color: l.statut == StatutCuisine.prete ? CouleursEtat.ok(context) : couleurs.outline,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${l.quantite}×',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: couleurs.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l.produit,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: l.statut == StatutCuisine.prete
                                ? couleurs.onSurfaceVariant
                                : couleurs.onSurface,
                            decoration: l.statut == StatutCuisine.prete ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                      if (plusieursPostes)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(l.activite, style: theme.textTheme.bodySmall),
                        ),
                      // Prix de la ligne (supervision)
                      if (lectureSeule && l.montant != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                Fcfa.formater(l.montant!),
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              if (l.quantite > 1)
                                Text(
                                  '${Fcfa.formater(l.prixUnitaire!)} l’unité',
                                  style: theme.textTheme.bodySmall?.copyWith(color: couleurs.onSurfaceVariant),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (autres > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '+ $autres article${autres > 1 ? 's' : ''} d’autres postes',
                  style: theme.textTheme.bodyMedium?.copyWith(color: couleurs.onSurfaceVariant),
                ),
              ),
            const SizedBox(height: 10),
            if (lectureSeule)
              // Supervision : total encadré à la place du bouton d'action
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Container(
                  key: const ValueKey('total-commande-cuisine'),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: couleurs.primary, width: 1.5),
                    color: couleurs.primary.withValues(alpha: 0.08),
                  ),
                  child: Row(
                    children: [
                      Text('Total', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text(
                        _total == null ? '—' : Fcfa.formater(_total!),
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                      ),
                    ],
                  ),
                ),
              )
            else
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(58),
                  textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  backgroundColor: etape == StatutCuisine.enPreparation ? CouleursEtat.ok(context) : null,
                  foregroundColor: etape == StatutCuisine.enPreparation ? Colors.black : null,
                ),
                onPressed: actif ? onAction : null,
                icon: Icon(icone, size: 26),
                label: Text(libelle),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

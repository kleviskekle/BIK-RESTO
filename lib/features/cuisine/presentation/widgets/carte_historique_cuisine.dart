import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/commande_cuisine.dart';

final _heure = DateFormat('HH:mm');

/// Commande terminée (historique) : lecture seule, aucun bouton d'action.
/// Heure de fin de préparation + détail des articles, pour vérification.
class CarteHistoriqueCuisine extends StatelessWidget {
  const CarteHistoriqueCuisine({super.key, required this.commande, required this.postes});

  final CommandeCuisine commande;
  final Set<String> postes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final c = commande;
    final lignes = c.lignesDuPoste(postes);
    final (icone, suivi) = switch (c.statut) {
      StatutCommande.prete => (Icons.room_service_outlined, 'En attente de récupération'),
      StatutCommande.recuperee => (Icons.directions_run, 'Récupérée'),
      StatutCommande.servie => (Icons.done_all, 'Servie'),
      StatutCommande.payee => (Icons.done_all, 'Récupérée · payée'),
      _ => (Icons.hourglass_top, 'Autres postes en cours'),
    };

    return Semantics(
      label: 'Commande ${c.numero ?? ''} terminée, lecture seule',
      child: Card(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: couleurs.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    c.numero == null ? '–' : 'N°${c.numero}',
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      [
                        c.type == TypeCommande.surPlace ? 'Sur place' : 'À emporter',
                        if (c.serveuse != null) c.serveuse!,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: couleurs.onSurfaceVariant),
                    ),
                  ),
                  Icon(Icons.lock_outline, size: 18, color: couleurs.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(Icons.check_circle, size: 18, color: CouleursEtat.ok(context)),
                  const SizedBox(width: 6),
                  Text(
                    c.termineLe == null ? 'Terminée' : 'Terminée à ${_heure.format(c.termineLe!)}',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              Row(
                children: [
                  Icon(icone, size: 16, color: couleurs.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      suivi,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: couleurs.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
              const Divider(height: 16),
              Expanded(
                child: ListView(
                  physics: const ClampingScrollPhysics(),
                  children: [
                    for (final l in lignes)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 40,
                              child: Text(
                                '${l.quantite}×',
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            Expanded(child: Text(l.produit, style: theme.textTheme.titleMedium)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

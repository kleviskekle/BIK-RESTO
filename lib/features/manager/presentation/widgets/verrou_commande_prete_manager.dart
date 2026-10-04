import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/manager_entities.dart';

final _fmtH = DateFormat('HH:mm');

/// Superposition plein écran qui bloque toute interaction sur le poste Manager
/// lorsqu'une commande passe au statut « prête ».
///
/// Le manager acquitte en appuyant sur « J'ai compris ».
/// Si plusieurs commandes sont prêtes simultanément, elles sont affichées
/// une par une : [enAttente] indique combien restent après celle-ci.
class VerrouCommandePreteManager extends StatelessWidget {
  const VerrouCommandePreteManager({
    super.key,
    required this.commande,
    required this.enAttente,
    required this.onDismiss,
  });

  final CommandeManager commande;
  final int enAttente;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = commande;
    return Material(
      color: Colors.black.withValues(alpha: 0.92),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Neon.emeraude.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                      border: Border.all(color: Neon.emeraude, width: 2),
                    ),
                    child: const Icon(Icons.room_service_rounded,
                        color: Neon.emeraude, size: 40),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    c.numero == null
                        ? 'Commande prête !'
                        : 'Commande #${c.numero} prête !',
                    style: const TextStyle(
                      color: Neon.emeraude,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.3,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 16,
                    children: [
                      _Info(
                        Icons.access_time,
                        _fmtH.format(c.preteLe ?? c.creeLe),
                      ),
                      if (c.serveuse != null)
                        _Info(Icons.person_outline, c.serveuse!),
                      if (c.numTable != null)
                        _Info(
                            Icons.table_restaurant_outlined, 'T. ${c.numTable}'),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Neon.carteHaute,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: Neon.emeraude.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final l in c.lignes)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Container(
                                  constraints:
                                      const BoxConstraints(minWidth: 30),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Neon.emeraude.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${l.quantite}×',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: Neon.emeraude,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    l.produit,
                                    style: const TextStyle(
                                        color: Neon.texte, fontSize: 14),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  Fcfa.formater(l.sousTotal),
                                  style: const TextStyle(
                                      color: Neon.gris, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        if (c.lignes.isNotEmpty) ...[
                          const Divider(height: 16, thickness: 0.5),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Total',
                                  style:
                                      TextStyle(color: Neon.gris, fontSize: 13)),
                              Text(
                                Fcfa.formater(c.total),
                                style: const TextStyle(
                                  color: Neon.texte,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (enAttente > 1) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: Neon.ambre.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                        border:
                            Border.all(color: Neon.ambre.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        '+ ${enAttente - 1} autre${enAttente > 2 ? 's' : ''} en attente',
                        style: const TextStyle(
                            color: Neon.ambre,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.check_circle_outline, size: 20),
                      label: const Text('J\'ai compris'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Neon.emeraude,
                        foregroundColor: Colors.black,
                        textStyle: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16),
                        padding:
                            const EdgeInsets.symmetric(vertical: 16),
                      ),
                      onPressed: onDismiss,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.icone, this.texte);
  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 14, color: Neon.gris),
          const SizedBox(width: 4),
          Text(texte, style: const TextStyle(color: Neon.gris, fontSize: 13)),
        ],
      );
}

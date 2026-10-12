import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../../taches/domain/tache_programmee.dart';
import '../../../taches/presentation/taches_providers.dart';

/// Panel de suivi des tâches assignées à la serveuse connectée.
/// Ouvert via showModalBottomSheet depuis PriseCommandePage.
class MesTachesSheet extends ConsumerWidget {
  const MesTachesSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mesTachesServeuseListProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, scroll) => Container(
        decoration: const BoxDecoration(
          color: Neon.carteHaute,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Neon.bordure,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
              child: Row(
                children: [
                  const Icon(Icons.assignment_outlined, color: Neon.ambre),
                  const SizedBox(width: 10),
                  Text(
                    'Mes tâches',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: async.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(
                  child: Text('Erreur : $e',
                      style: const TextStyle(color: Neon.crimson)),
                ),
                data: (taches) => taches.isEmpty
                    ? const _EtatVide()
                    : _ListeTaches(taches: taches, scroll: scroll),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EtatVide extends StatelessWidget {
  const _EtatVide();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.task_alt, size: 48, color: Neon.gris),
          SizedBox(height: 12),
          Text(
            'Aucune tâche assignée',
            style: TextStyle(color: Neon.gris, fontSize: 15),
          ),
        ],
      ),
    );
  }
}

class _ListeTaches extends StatelessWidget {
  const _ListeTaches({required this.taches, required this.scroll});

  final List<TacheProgrammee> taches;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final encours = taches.where((t) => t.status == StatutTache.started).toList();
    final attente = taches.where((t) => t.status == StatutTache.pending).toList();
    final terminees = taches.where((t) => t.status == StatutTache.completed).toList();

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (encours.isNotEmpty) ...[
          _EnTete(titre: 'En cours', couleur: Neon.cyan, nombre: encours.length),
          for (final t in encours) _CarteTache(tache: t),
          const SizedBox(height: 12),
        ],
        if (attente.isNotEmpty) ...[
          _EnTete(titre: 'En attente', couleur: Neon.ambre, nombre: attente.length),
          for (final t in attente) _CarteTache(tache: t),
          const SizedBox(height: 12),
        ],
        if (terminees.isNotEmpty) ...[
          _EnTete(titre: 'Terminées', couleur: Neon.emeraude, nombre: terminees.length),
          for (final t in terminees) _CarteTache(tache: t),
        ],
      ],
    );
  }
}

class _EnTete extends StatelessWidget {
  const _EnTete({required this.titre, required this.couleur, required this.nombre});

  final String titre;
  final Color couleur;
  final int nombre;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: couleur, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            titre,
            style: TextStyle(
                color: couleur,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8),
          ),
          const SizedBox(width: 6),
          Text('($nombre)',
              style: const TextStyle(color: Neon.gris, fontSize: 12)),
        ],
      ),
    );
  }
}

class _CarteTache extends ConsumerWidget {
  const _CarteTache({required this.tache});

  final TacheProgrammee tache;

  Color get _couleur => switch (tache.status) {
        StatutTache.pending => Neon.ambre,
        StatutTache.started => Neon.cyan,
        StatutTache.completed => Neon.emeraude,
      };

  String _formatDateHeure() {
    final d = tache.executionTime;
    final now = DateTime.now();
    final h = d.hour.toString().padLeft(2, '0');
    final min = d.minute.toString().padLeft(2, '0');
    final estAujourdhui =
        d.year == now.year && d.month == now.month && d.day == now.day;
    if (estAujourdhui) return "$h:$min aujourd'hui";
    const mois = [
      'jan.', 'fév.', 'mar.', 'avr.', 'mai', 'juin',
      'juil.', 'août', 'sep.', 'oct.', 'nov.', 'déc.',
    ];
    return '${d.day} ${mois[d.month - 1]} à $h:$min';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: Neon.carte,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: _couleur.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 42,
              decoration:
                  BoxDecoration(color: _couleur, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tache.title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 14)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(Icons.schedule, size: 12, color: Neon.gris),
                      const SizedBox(width: 3),
                      Text(_formatDateHeure(),
                          style: const TextStyle(color: Neon.gris, fontSize: 11)),
                      if (tache.recurrence.recurrente) ...[
                        const SizedBox(width: 8),
                        const Icon(Icons.repeat, size: 12, color: Neon.cyan),
                        const SizedBox(width: 2),
                        Text(tache.recurrence.libelle,
                            style: const TextStyle(
                                color: Neon.cyan, fontSize: 11)),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (tache.status == StatutTache.pending)
              _BoutonAction(
                label: 'Commencer',
                couleur: Neon.cyan,
                onTap: () async {
                  final ok = await executerAction(
                    context,
                    ref,
                    () => ref.read(actionsTachesProvider).demarrerTache(tache.id),
                  );
                  if (ok) ref.invalidate(mesTachesServeuseListProvider);
                },
              ),
            if (tache.status == StatutTache.started)
              _BoutonAction(
                label: 'Terminer',
                couleur: Neon.emeraude,
                onTap: () async {
                  final ok = await executerAction(
                    context,
                    ref,
                    () => ref.read(actionsTachesProvider).terminerTache(tache.id),
                  );
                  if (ok) ref.invalidate(mesTachesServeuseListProvider);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _BoutonAction extends StatelessWidget {
  const _BoutonAction(
      {required this.label, required this.couleur, required this.onTap});

  final String label;
  final Color couleur;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: couleur.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: couleur.withValues(alpha: 0.6)),
        ),
        child: Text(
          label,
          style: TextStyle(
              color: couleur, fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

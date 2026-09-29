import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/admin_entities.dart';
import '../controllers/admin_providers.dart';
import 'barres_jours.dart';

/// Performance des activités sur la période choisie.
class VuePerformance extends ConsumerWidget {
  const VuePerformance({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final jours = ref.watch(periodeProvider);
    final performance = ref.watch(performanceProvider);

    return RefreshIndicator(
      onRefresh: () => ref.refresh(performanceProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 7, label: Text('7 jours')),
                ButtonSegment(value: 30, label: Text('30 jours')),
                ButtonSegment(value: 90, label: Text('90 jours')),
              ],
              selected: {jours},
              onSelectionChanged: (s) => ref.read(periodeProvider.notifier).state = s.first,
            ),
          ),
          const SizedBox(height: 16),
          ...performance.when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            loading: () => const [Center(child: CircularProgressIndicator())],
            error: (e, _) => [Text('$e')],
            data: (p) => [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  TuileChiffre(
                    titre: 'Chiffre d’affaires',
                    valeur: Fcfa.formater(p.ca),
                    detail: EtiquetteEvolution(p.evolutionPct),
                    principal: true,
                  ),
                  TuileChiffre(
                    titre: 'Charges échues',
                    valeur: Fcfa.formater(p.charges),
                    detail: Text(
                      p.chargesNonAffectees > 0
                          ? 'dont ${Fcfa.formater(p.chargesNonAffectees)} communes'
                          : 'toutes affectées',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TuileChiffre(
                    titre: 'Résultat',
                    valeur: Fcfa.formater(p.resultat),
                    detail: Text('CA − charges', style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Chiffre d’affaires par jour', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 12),
                      BarresJours(points: p.parJour),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Par activité', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final a in p.activites) _CarteActivite(a, total: p.ca),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CarteActivite extends StatelessWidget {
  const _CarteActivite(this.a, {required this.total});

  final PerformanceActivite a;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final part = total == 0 ? 0.0 : a.ca / total;

    Widget ligne(String libelle, String valeur) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(
            children: [
              Expanded(child: Text(libelle, style: theme.textTheme.bodySmall)),
              Text(valeur, style: theme.textTheme.bodyMedium),
            ],
          ),
        );

    return SizedBox(
      width: 280,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(a.activite, style: theme.textTheme.titleMedium)),
                  EtiquetteEvolution(a.evolutionPct),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                Fcfa.formater(a.ca),
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Tooltip(
                message: '${(part * 100).round()} % du chiffre d’affaires',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: part,
                    minHeight: 8,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
              Text('${(part * 100).round()} % du total', style: theme.textTheme.bodySmall),
              const Divider(height: 16),
              ligne('Articles vendus', '${a.articles}'),
              ligne('Charges affectées', Fcfa.formater(a.charges)),
              ligne('Marge', Fcfa.formater(a.marge)),
            ],
          ),
        ),
      ),
    );
  }
}

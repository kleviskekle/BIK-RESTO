import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/kds_providers.dart';

/// Choix des activités affichées sur cette tablette (ex. poste grill).
class SelecteurPostes extends ConsumerWidget {
  const SelecteurPostes({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activites = ref.watch(activitesProvider);
    final postes = ref.watch(postesProvider);
    final ctrl = ref.read(postesProvider.notifier);

    return SafeArea(
      child: activites.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (e, _) => Padding(padding: const EdgeInsets.all(24), child: Text('$e')),
        data: (liste) => ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Postes affichés sur cette tablette',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            CheckboxListTile(
              value: postes.isEmpty,
              title: const Text('Tous les postes'),
              onChanged: (_) => ctrl.definir({}),
            ),
            const Divider(),
            for (final a in liste)
              CheckboxListTile(
                value: postes.contains(a.id),
                title: Text(a.nom),
                onChanged: (coche) => ctrl.definir(
                  coche == true ? {...postes, a.id} : ({...postes}..remove(a.id)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

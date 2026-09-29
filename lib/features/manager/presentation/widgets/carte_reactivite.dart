import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/durees.dart';
import '../controllers/manager_providers.dart';

/// Réactivité du service : délai entre « prête » (cuisine) et « récupérée »
/// (glissement de la serveuse), par serveuse, et plats qui attendent.
class CarteReactivite extends ConsumerWidget {
  const CarteReactivite({super.key});

  static const _seuilAttente = Duration(minutes: 5);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final reactivite = ref.watch(reactiviteProvider);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: reactivite.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('$e'),
          data: (r) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.directions_run),
                  const SizedBox(width: 8),
                  Expanded(
                    child:
                        Text('Réactivité du service (prête → récupérée)', style: theme.textTheme.titleMedium),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 28,
                runSpacing: 8,
                children: [
                  _Chiffre('Délai moyen', r.nbRecuperees == 0 ? '—' : Durees.court(r.delaiMoyen)),
                  _Chiffre('Médian', r.nbRecuperees == 0 ? '—' : Durees.court(r.delaiMedian)),
                  _Chiffre('Le plus long', r.nbRecuperees == 0 ? '—' : Durees.court(r.delaiMax)),
                  _Chiffre('Plats récupérés', '${r.nbRecuperees}'),
                ],
              ),
              if (r.parServeuse.isNotEmpty) ...[
                const Divider(height: 24),
                Text('Par serveuse', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                for (final (serveuse, nb, delai) in r.parServeuse)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Expanded(child: Text(serveuse)),
                        Text('$nb plat${nb > 1 ? 's' : ''} · ', style: theme.textTheme.bodySmall),
                        Text(Durees.court(delai), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
              ],
              const Divider(height: 24),
              Text('En attente de récupération', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              if (r.enAttente.isEmpty)
                Row(
                  children: [
                    Icon(Icons.check_circle, size: 18, color: CouleursEtat.ok(context)),
                    const SizedBox(width: 6),
                    const Text('Aucun plat en attente'),
                  ],
                )
              else
                for (final (numero, serveuse, depuis) in r.enAttente)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Icon(
                          depuis >= _seuilAttente ? Icons.warning_amber : Icons.schedule,
                          size: 18,
                          color: depuis >= _seuilAttente
                              ? CouleursEtat.retard(context)
                              : CouleursEtat.attention(context),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${numero == null ? 'Commande' : 'N°$numero'}${serveuse == null ? '' : ' · $serveuse'}',
                          ),
                        ),
                        Text(
                          'depuis ${Durees.court(depuis)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: depuis >= _seuilAttente ? CouleursEtat.retard(context) : null,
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

class _Chiffre extends StatelessWidget {
  const _Chiffre(this.libelle, this.valeur);

  final String libelle;
  final String valeur;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(libelle, style: theme.textTheme.labelMedium),
        Text(valeur, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
      ],
    );
  }
}

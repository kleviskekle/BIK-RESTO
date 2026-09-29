import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/manager_entities.dart';
import '../controllers/manager_providers.dart';

/// Encaissé vs à encaisser par serveuse, toutes catégories confondues
/// (Cuisine, Bar, Glacier, Brochettes). Une commande est encaissée dès que la
/// serveuse a glissé pour confirmer sa récupération.
class CarteEncaissementsServeuses extends ConsumerWidget {
  const CarteEncaissementsServeuses({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final synthese = ref.watch(syntheseServeusesProvider);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: synthese.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('$e'),
          data: (liste) {
            final totalEncaisse = liste.fold<int>(0, (s, x) => s + x.encaisse);
            final totalAEncaisser = liste.fold<int>(0, (s, x) => s + x.aEncaisser);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.account_balance_wallet_outlined),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Encaissements par serveuse', style: theme.textTheme.titleMedium)),
                  ],
                ),
                Text(
                  'Toutes catégories · encaissé au glissement de récupération',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                if (liste.isEmpty)
                  const Text('Aucune vente aujourd’hui.')
                else ...[
                  for (final s in liste) _LigneServeuse(s),
                  const Divider(height: 20),
                  _Montants(
                    libelle: 'Total',
                    encaisse: totalEncaisse,
                    aEncaisser: totalAEncaisser,
                    fort: true,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LigneServeuse extends StatelessWidget {
  const _LigneServeuse(this.s);

  final SyntheseServeuse s;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final details = [
      '${s.nbCommandes} commande${s.nbCommandes > 1 ? 's' : ''}',
      if (s.especes > 0) 'dont espèces ${Fcfa.formater(s.especes)}',
      if (s.nbEnPreparation > 0) '${s.nbEnPreparation} en préparation',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Montants(libelle: s.serveuse, encaisse: s.encaisse, aEncaisser: s.aEncaisser),
          Text(details, style: theme.textTheme.bodySmall),
          if (s.nbPretes > 0)
            Row(
              children: [
                Icon(Icons.room_service, size: 14, color: CouleursEtat.attention(context)),
                const SizedBox(width: 4),
                Text(
                  '${s.nbPretes} prête${s.nbPretes > 1 ? 's' : ''} à récupérer',
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// « Nom — Encaissé X · À encaisser Y », sur une ou deux lignes selon la place.
class _Montants extends StatelessWidget {
  const _Montants(
      {required this.libelle, required this.encaisse, required this.aEncaisser, this.fort = false});

  final String libelle;
  final int encaisse;
  final int aEncaisser;
  final bool fort;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleSmall?.copyWith(fontWeight: fort ? FontWeight.w800 : FontWeight.w600);
    return Wrap(
      spacing: 16,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(width: 150, child: Text(libelle, style: style, overflow: TextOverflow.ellipsis)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle, size: 16, color: CouleursEtat.ok(context)),
            const SizedBox(width: 4),
            Text('Encaissé ${Fcfa.formater(encaisse)}', style: style),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.schedule, size: 16, color: CouleursEtat.attention(context)),
            const SizedBox(width: 4),
            Text('À encaisser ${Fcfa.formater(aEncaisser)}', style: style),
          ],
        ),
      ],
    );
  }
}

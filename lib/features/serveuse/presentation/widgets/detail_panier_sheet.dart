import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/panier.dart';
import '../controllers/prise_commande_providers.dart';

/// Récapitulatif de la commande : − / + par article, suppression d'un article,
/// vider. Un article à 0 sort du panier ; le tiroir se ferme quand le panier
/// devient vide.
class DetailPanierSheet extends ConsumerWidget {
  const DetailPanierSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final panier = ref.watch(panierProvider);
    final ctrl = ref.read(panierProvider.notifier);
    final theme = Theme.of(context);

    ref.listen(panierProvider.select((p) => p.estVide), (avant, vide) {
      if (vide && avant == false && Navigator.of(context).canPop()) Navigator.of(context).pop();
    });

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Détail de la commande', style: theme.textTheme.titleLarge),
                        Text('${panier.nbArticles} article(s)', style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: panier.estVide ? null : ctrl.vider,
                    icon: const Icon(Icons.delete_sweep_outlined),
                    label: const Text('Vider'),
                  ),
                ],
              ),
            ),
            const Divider(),
            if (panier.estVide)
              const Padding(padding: EdgeInsets.all(32), child: Text('Le panier est vide.'))
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: panier.lignes.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) => _LigneDetail(panier.lignes[i]),
                ),
              ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Row(
                children: [
                  Text('Total', style: theme.textTheme.titleMedium),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        Fcfa.formater(panier.total),
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LigneDetail extends ConsumerWidget {
  const _LigneDetail(this.l);

  final LignePanier l;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ctrl = ref.read(panierProvider.notifier);
    final max = l.produit.quantiteMax;
    final peutAjouter = max == null || l.quantite < max;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.produit.nom, style: theme.textTheme.titleSmall),
                Text(
                  '${Fcfa.formater(l.produit.prix)} × ${l.quantite} = ${Fcfa.formater(l.sousTotal)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'Retirer un',
            onPressed: () => ctrl.retirer(l.produit.id),
            icon: const Icon(Icons.remove),
          ),
          SizedBox(
            width: 32,
            child: Text('${l.quantite}', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
          ),
          IconButton.filledTonal(
            tooltip: peutAjouter ? 'Ajouter un' : 'Stock maximum atteint',
            onPressed: peutAjouter ? () => ctrl.ajouter(l.produit) : null,
            icon: const Icon(Icons.add),
          ),
          IconButton(
            tooltip: 'Supprimer l’article',
            onPressed: () => ctrl.supprimerLigne(l.produit.id),
            icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
          ),
        ],
      ),
    );
  }
}

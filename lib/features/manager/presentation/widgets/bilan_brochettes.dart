import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../controllers/manager_providers.dart';

/// Bilan du jour du poste grillade : chiffre d'affaires, volume par article, stocks.
class BilanBrochettes extends ConsumerWidget {
  const BilanBrochettes({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final bilan = ref.watch(bilanBrochettesProvider);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: bilan.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('$e'),
          data: (b) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.outdoor_grill_outlined),
                  const SizedBox(width: 8),
                  Text('Bilan du poste Brochettes', style: theme.textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 24,
                runSpacing: 8,
                children: [
                  _Chiffre('Vendu aujourd’hui', Fcfa.formater(b.caVendu)),
                  _Chiffre('Dont encaissé', Fcfa.formater(b.caEncaisse)),
                  _Chiffre('Articles vendus', '${b.nbArticles}'),
                ],
              ),
              const SizedBox(height: 16),
              if (b.articles.isEmpty)
                const Text('Aucun article dans la catégorie Brochettes.')
              else
                _TableArticles(b.articles),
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

class _TableArticles extends StatelessWidget {
  const _TableArticles(this.articles);

  final List<ArticleBilan> articles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entete = theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    Widget ligne(List<Widget> cellules, {bool separateur = true}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: separateur
              ? BoxDecoration(border: Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant)))
              : null,
          child: Row(children: [
            Expanded(flex: 4, child: cellules[0]),
            Expanded(flex: 2, child: Align(alignment: Alignment.centerRight, child: cellules[1])),
            Expanded(flex: 3, child: Align(alignment: Alignment.centerRight, child: cellules[2])),
            Expanded(flex: 3, child: Align(alignment: Alignment.centerRight, child: cellules[3])),
          ]),
        );

    return Column(
      children: [
        ligne([
          Text('Article', style: entete),
          Text('Vendus', style: entete),
          Text('Montant', style: entete),
          Text('Stock', style: entete),
        ]),
        for (final a in articles)
          ligne([
            Text(
              a.enVente ? a.produit : '${a.produit} (hors vente)',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text('${a.quantite}', style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(Fcfa.formater(a.montant)),
            _Stock(a),
          ]),
      ],
    );
  }
}

/// Stock avec icône + libellé en cas d'alerte (jamais la couleur seule).
class _Stock extends StatelessWidget {
  const _Stock(this.a);

  final ArticleBilan a;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!a.suiviStock) {
      return Text('non suivi', style: theme.textTheme.bodySmall);
    }
    if (!a.stockBas) return Text('${a.stock}');
    final couleur = a.stock == 0 ? theme.colorScheme.error : Neon.ambre;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(a.stock == 0 ? Icons.error : Icons.warning_amber, size: 16, color: couleur),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            a.stock == 0 ? 'Rupture' : '${a.stock} (bas)',
            style: TextStyle(color: couleur, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

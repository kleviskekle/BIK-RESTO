import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/dates.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/admin_entities.dart';
import '../controllers/admin_providers.dart';
import 'barres_jours.dart';

/// Prévisions des ventes et des charges à payer avant le 5.
class VuePrevisions extends ConsumerWidget {
  const VuePrevisions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final previsions = ref.watch(previsionsProvider);

    return RefreshIndicator(
      onRefresh: () => ref.refresh(previsionsProvider.future),
      child: previsions.when(
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(32), child: Text('$e'))]),
        data: (p) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (p.historiqueFaible)
              _Bandeau(
                icone: Icons.info_outline,
                texte: 'Prévisions peu fiables : seulement ${p.joursHistorique} jour(s) de ventes '
                    'sur les 28 derniers. Elles s’affineront avec l’activité.',
              ),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                TuileChiffre(
                  titre: 'Moyenne par jour',
                  valeur: Fcfa.formater(p.moyenneJour),
                  detail: Text('sur 28 jours', style: theme.textTheme.bodySmall),
                ),
                TuileChiffre(
                  titre: 'Mois en cours',
                  valeur: Fcfa.formater(p.moisRealise),
                  detail: Text('réalisé à ce jour', style: theme.textTheme.bodySmall),
                ),
                TuileChiffre(
                  titre: 'Fin de mois prévue',
                  valeur: Fcfa.formater(p.moisPrevu),
                  detail: Text('réalisé + prévision', style: theme.textTheme.bodySmall),
                  principal: true,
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
                    Text('Ventes prévues sur 7 jours', style: theme.textTheme.titleMedium),
                    Text(
                      'Moyenne des 4 derniers mêmes jours de la semaine',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    BarresJours(
                      points: p.semaine,
                      hauteur: 140,
                      libelleSerie: 'Ventes prévues',
                      etiquettesSemaine: true,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _CarteEcheance(p),
          ],
        ),
      ),
    );
  }
}

class _CarteEcheance extends StatelessWidget {
  const _CarteEcheance(this.p);

  final Previsions p;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final aujourdhui = DateTime.now();
    final solde = p.soldeAvantEcheance;
    final (icone, message, couleur) = solde >= 0
        ? (Icons.check_circle, 'Couvert : ${Fcfa.formater(solde)} de marge', Colors.green.shade700)
        : (Icons.error, 'Manque prévu : ${Fcfa.formater(-solde)}', theme.colorScheme.error);

    Widget ligne(String libelle, int montant, {bool fort = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Expanded(child: Text(libelle)),
              Text(
                Fcfa.formater(montant),
                style: fort ? const TextStyle(fontWeight: FontWeight.w700) : null,
              ),
            ],
          ),
        );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Échéance du ${Dates.jourMois(p.echeance)} (loyer, salaires…)',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            ligne('Ventes prévues d’ici là', p.ventesAvantEcheance),
            ligne('Charges à payer', p.chargesAvantEcheance),
            const Divider(),
            Row(
              children: [
                Icon(icone, color: couleur, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(message, style: TextStyle(color: couleur, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (p.chargesAPayer.isEmpty)
              Text(
                'Aucune charge non payée d’ici le ${Dates.jourMois(p.echeance)}. '
                'Ajoutez loyer et salaires dans « Charges ».',
                style: theme.textTheme.bodySmall,
              )
            else
              for (final c in p.chargesAPayer)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    c.enRetard(aujourdhui) ? Icons.warning_amber : Icons.event,
                    color: c.enRetard(aujourdhui) ? theme.colorScheme.error : null,
                  ),
                  title: Text(c.libelle),
                  subtitle: Text([
                    c.categorie.libelle,
                    if (c.dateEcheance != null)
                      '${c.enRetard(aujourdhui) ? 'en retard depuis le' : 'le'} ${Dates.jourMois(c.dateEcheance!)}',
                    if (c.restaurant != null) c.restaurant!,
                  ].join(' · ')),
                  trailing: Text(Fcfa.formater(c.montant)),
                ),
          ],
        ),
      ),
    );
  }
}

class _Bandeau extends StatelessWidget {
  const _Bandeau({required this.icone, required this.texte});

  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icone),
              const SizedBox(width: 10),
              Expanded(child: Text(texte)),
            ],
          ),
        ),
      ),
    );
  }
}

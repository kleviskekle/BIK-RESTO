import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/fcfa.dart';
import '../../../manager/domain/entities/ventes_semaine.dart';
import '../../../manager/presentation/controllers/ventes_semaine_providers.dart';
import '../../../manager/presentation/widgets/graphique_semaine.dart';
import '../controllers/admin_providers.dart';

/// Semaine en cours pour l'admin : établissement choisi dans le filtre, ou
/// le sien quand « Tous les établissements » est sélectionné.
final ventesSemaineAdminProvider = FutureProvider.autoDispose<VentesSemaine>((ref) {
  final rid = ref.watch(filtreEtablissementProvider);
  return ref.watch(ventesSemaineRepositoryProvider).lire(restaurantId: rid);
});

/// Carte « Ventes de la semaine » de l'écran Performance de l'admin : même
/// graphique que la carte « Encaissé aujourd'hui » du gérant (lundi ->
/// dimanche, chiffre d'affaires encaissé et nombre de commandes, semaine
/// dernière en fond).
class CarteVentesSemaine extends ConsumerWidget {
  const CarteVentesSemaine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final semaine = ref.watch(ventesSemaineAdminProvider).valueOrNull;
    final etablissements = ref.watch(etablissementsProvider).valueOrNull ?? const [];
    final filtre = ref.watch(filtreEtablissementProvider);
    final nom = etablissements.where((e) => e.id == filtre).firstOrNull?.nom;

    final resume = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(nom == null ? 'Ventes de la semaine' : 'Ventes de la semaine · $nom',
            style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            Fcfa.formater(semaine?.totalCa ?? 0),
            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        Text(
          '${semaine?.totalCommandes ?? 0} commande${(semaine?.totalCommandes ?? 0) > 1 ? 's' : ''} '
          'encaissée${(semaine?.totalCommandes ?? 0) > 1 ? 's' : ''} depuis lundi',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(builder: (context, c) {
          final largeur = (c.maxWidth * 0.5).clamp(140.0, 360.0);
          return Row(
            children: [
              Expanded(child: resume),
              const SizedBox(width: 12),
              SizedBox(
                width: largeur,
                child: GraphiqueSemaine(source: ventesSemaineAdminProvider),
              ),
            ],
          );
        }),
      ),
    );
  }
}

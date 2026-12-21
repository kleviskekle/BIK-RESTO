import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/ventes_semaine.dart';
import '../controllers/ventes_semaine_providers.dart';

const _lettres = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
const _noms = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'];

/// Montant court pour le graphique : 81 800 -> « 81,8k », 1 250 000 -> « 1,25M ».
@visibleForTesting
String montantCourt(int v) {
  String decimal(double x, int chiffres) {
    final s = x.toStringAsFixed(chiffres).replaceAll('.', ',');
    return s.contains(',') ? s.replaceFirst(RegExp(r',?0+$'), '') : s;
  }

  if (v >= 1000000) return '${decimal(v / 1000000, 2)}M';
  if (v >= 1000) return '${decimal(v / 1000, 1)}k';
  return '$v';
}

/// Petit graphique de la semaine (lundi -> dimanche) dans la carte
/// « Encaissé aujourd'hui » : une barre par jour pour le chiffre d'affaires
/// encaissé, le nombre de commandes au-dessus, et en fond la barre du même
/// jour de la semaine précédente pour voir si les ventes progressent.
/// Toucher un jour affiche son détail.
class GraphiqueSemaine extends ConsumerStatefulWidget {
  const GraphiqueSemaine({super.key, this.source});

  /// Données à afficher ; par défaut l'établissement du tableau de bord
  /// manager ([ventesSemaineProvider]). L'admin passe le sien.
  final ProviderListenable<AsyncValue<VentesSemaine>>? source;

  @override
  ConsumerState<GraphiqueSemaine> createState() => _GraphiqueSemaineState();
}

class _GraphiqueSemaineState extends ConsumerState<GraphiqueSemaine> {
  int? _choisi;

  @override
  Widget build(BuildContext context) {
    final etat = ref.watch(widget.source ?? ventesSemaineProvider);
    return etat.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const SizedBox(height: 96),
      error: (e, _) => SizedBox(
        height: 96,
        child: Center(
          child: Text(
            e is ServeurFailure && e.message.contains('Fonctions SQL absentes')
                ? 'Graphique de la semaine après la mise à jour de la base (089)'
                : 'Graphique indisponible',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10, color: Neon.gris),
          ),
        ),
      ),
      data: _graphique,
    );
  }

  Widget _graphique(VentesSemaine s) {
    if (s.jours.length != 7) return const SizedBox.shrink();
    final auj = s.indexAujourdhui;
    final choisi = _choisi ?? (auj >= 0 ? auj : 6);
    final max = s.caMax;
    final jour = s.jours[choisi];
    final passe = auj < 0 || choisi <= auj;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 62,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: _Barre(
                    jour: s.jours[i],
                    max: max,
                    aujourdhui: i == auj,
                    aVenir: auj >= 0 && i > auj,
                    choisi: i == choisi,
                    onTap: () => setState(() => _choisi = i),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _choisi = i),
                  child: Text(
                    _lettres[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: i == choisi || i == auj ? FontWeight.w800 : FontWeight.w500,
                      color: i == choisi
                          ? Neon.emeraude
                          : (i == auj ? Neon.texte : Neon.gris),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          passe
              ? '${_noms[choisi]} : ${Fcfa.formater(jour.caFcfa)} · ${jour.nbCommandes} cmd'
              : '${_noms[choisi]} : à venir',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Neon.texte),
        ),
        Text(
          'Sem. dernière : ${montantCourt(jour.caSemainePrecedente)} · ${jour.nbSemainePrecedente} cmd',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: TextStyle(fontSize: 9.5, color: Neon.gris),
        ),
      ],
    );
  }
}

class _Barre extends StatelessWidget {
  const _Barre({
    required this.jour,
    required this.max,
    required this.aujourdhui,
    required this.aVenir,
    required this.choisi,
    required this.onTap,
  });

  final VenteJour jour;
  final int max;
  final bool aujourdhui;
  final bool aVenir;
  final bool choisi;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Hauteur utile des barres (le reste sert au nombre de commandes).
    const hauteur = 46.0;
    double h(int v) => max <= 0 || v <= 0 ? 0 : (v / max * hauteur).clamp(2.0, hauteur);

    final couleur = aujourdhui || choisi ? Neon.emeraude : Neon.emeraude.withValues(alpha: 0.6);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (!aVenir && jour.nbCommandes > 0)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${jour.nbCommandes}',
                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Neon.texte),
                ),
              ),
            const SizedBox(height: 2),
            SizedBox(
              height: hauteur,
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  // Même jour la semaine précédente (repère en fond)
                  Container(
                    height: h(jour.caSemainePrecedente),
                    decoration: BoxDecoration(
                      color: Neon.gris.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: Neon.gris.withValues(alpha: 0.35), width: 0.6),
                    ),
                  ),
                  if (!aVenir)
                    FractionallySizedBox(
                      widthFactor: 0.62,
                      child: Container(
                        height: h(jour.caFcfa),
                        decoration: BoxDecoration(
                          color: couleur,
                          borderRadius: BorderRadius.circular(3),
                          boxShadow: aujourdhui
                              ? [BoxShadow(color: Neon.emeraude.withValues(alpha: 0.5), blurRadius: 8)]
                              : null,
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

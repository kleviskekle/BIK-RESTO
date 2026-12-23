import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/dates.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/admin_entities.dart';
import '../controllers/admin_providers.dart';
import 'barres_jours.dart';
import 'carte_ventes_semaine.dart';
import '../../../mise_en_place/presentation/suivi_mise_en_place.dart';
import '../../../stock_cuisine/presentation/vue_stock_cuisine.dart';

// ---------------------------------------------------------------------------
// Raccourcis de période
// ---------------------------------------------------------------------------

typedef _Raccourci = ({String libelle, int jours});

const List<_Raccourci> _kRaccourcis = [
  (libelle: '7 jours', jours: 7),
  (libelle: '1 mois', jours: 30),
  (libelle: '2 mois', jours: 60),
  (libelle: '3 mois', jours: 90),
  (libelle: '6 mois', jours: 180),
  (libelle: '1 an', jours: 365),
  (libelle: '2 ans', jours: 730),
  (libelle: '5 ans', jours: 1825),
  (libelle: 'Tout', jours: 3650),
];

// ---------------------------------------------------------------------------
// Agrégation des points journaliers selon la granularité
// ---------------------------------------------------------------------------

DateTime _cleAggregation(DateTime d, String granularite) => switch (granularite) {
      'semaine' => d.subtract(Duration(days: d.weekday - 1)),
      'mois' => DateTime(d.year, d.month),
      'trimestre' => DateTime(d.year, (d.month - 1) ~/ 3 * 3 + 1),
      _ => d,
    };

List<PointJour> _agreger(List<PointJour> points, String granularite) {
  if (granularite == 'jour') return points;
  final Map<DateTime, int> groupes = {};
  for (final p in points) {
    final k = _cleAggregation(p.jour, granularite);
    groupes[k] = (groupes[k] ?? 0) + p.montant;
  }
  return (groupes.entries.map((e) => PointJour(e.key, e.value)).toList()
    ..sort((a, b) => a.jour.compareTo(b.jour)));
}

String _titreCarte(ConfigPeriode config) => switch (config.granularite) {
      'semaine' => "CA par semaine",
      'mois' => "CA par mois",
      'trimestre' => "CA par trimestre",
      _ => "Chiffre d’affaires par jour",
    };

// ---------------------------------------------------------------------------
// Widget principal
// ---------------------------------------------------------------------------

class VuePerformance extends ConsumerStatefulWidget {
  const VuePerformance({super.key});

  @override
  ConsumerState<VuePerformance> createState() => _VuePerformanceState();
}

class _VuePerformanceState extends ConsumerState<VuePerformance> {
  String? _raccourciSelectionne = '1 mois';
  bool _modePersonnalise = false;
  bool _modeCompPerso = false;

  void _selectionnerRaccourci(String libelle, int jours) {
    setState(() {
      _raccourciSelectionne = libelle;
      _modePersonnalise = false;
      _modeCompPerso = false;
    });
    ref.read(configPeriodeProvider.notifier).state =
        ConfigPeriode.jours(jours, libelle: libelle);
  }

  Future<void> _ouvrirSelectionPlage() async {
    final config = ref.read(configPeriodeProvider);
    final plage = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: config.debut, end: config.fin),
      helpText: "Sélectionner une période",
      saveText: "Confirmer",
      fieldStartLabelText: "Début",
      fieldEndLabelText: "Fin",
    );
    if (plage == null || !mounted) return;
    final debut = DateTime(plage.start.year, plage.start.month, plage.start.day);
    final fin = DateTime(plage.end.year, plage.end.month, plage.end.day);
    setState(() {
      _raccourciSelectionne = null;
      _modePersonnalise = true;
      _modeCompPerso = false;
    });
    ref.read(configPeriodeProvider.notifier).state = ConfigPeriode(
      debut: debut,
      fin: fin,
      libelle: 'Personnalisé',
    );
  }

  Future<void> _ouvrirSelectionComparaison() async {
    final config = ref.read(configPeriodeProvider);
    final plage = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: config.debutComp != null && config.finComp != null
          ? DateTimeRange(start: config.debutComp!, end: config.finComp!)
          : null,
      helpText: "Période de comparaison",
      saveText: "Comparer",
      fieldStartLabelText: "Début comp.",
      fieldEndLabelText: "Fin comp.",
    );
    if (plage == null || !mounted) return;
    final debutComp = DateTime(plage.start.year, plage.start.month, plage.start.day);
    final finComp = DateTime(plage.end.year, plage.end.month, plage.end.day);
    setState(() => _modeCompPerso = true);
    ref.read(configPeriodeProvider.notifier).state = ConfigPeriode(
      debut: config.debut,
      fin: config.fin,
      libelle: config.libelle,
      debutComp: debutComp,
      finComp: finComp,
    );
  }

  void _reinitialiserComparaison() {
    setState(() => _modeCompPerso = false);
    final config = ref.read(configPeriodeProvider);
    ref.read(configPeriodeProvider.notifier).state = ConfigPeriode(
      debut: config.debut,
      fin: config.fin,
      libelle: config.libelle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(configPeriodeProvider);
    final performance = ref.watch(performanceProvider);

    return RefreshIndicator(
      onRefresh: () {
        ref.invalidate(ventesSemaineAdminProvider);
        return ref.refresh(performanceProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Stocks cuisine : visible dès qu'un ingrédient est suivi ; bip et
          // notification quand la cuisine signale un manque.
          CarteStockCuisine(restaurantId: ref.watch(filtreEtablissementProvider)),
          // Mise en place shawarma : suivi discret, rappel si un lot proposé attend.
          CarteMiseEnPlace(restaurantId: ref.watch(filtreEtablissementProvider)),
          const CarteVentesSemaine(),
          const SizedBox(height: 16),
          _ChipsPeriode(
            raccourcis: _kRaccourcis,
            selectionne: _raccourciSelectionne,
            modePersonnalise: _modePersonnalise,
            onRaccourci: _selectionnerRaccourci,
            onPersonnalise: _ouvrirSelectionPlage,
          ),
          const SizedBox(height: 8),
          _InfoPeriode(
            config: config,
            modeCompPerso: _modeCompPerso,
            onDefinirComparaison: _ouvrirSelectionComparaison,
            onReinit: _reinitialiserComparaison,
          ),
          const SizedBox(height: 16),
          ...performance.when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            loading: () => const [Center(child: CircularProgressIndicator())],
            error: (e, _) => [Text('$e')],
            data: (p) => _contenu(context, p, config),
          ),
        ],
      ),
    );
  }

  List<Widget> _contenu(BuildContext context, Performance p, ConfigPeriode config) {
    final theme = Theme.of(context);
    return [
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          TuileChiffre(
            titre: "Chiffre d’affaires",
            valeur: Fcfa.formater(p.ca),
            detail: _detailEvolution(p.evolutionPct, p.ca - p.caPrecedent),
            principal: true,
          ),
          TuileChiffre(
            titre: 'Charges échues',
            valeur: Fcfa.formater(p.charges),
            detail: _detailCharges(context, p),
          ),
          TuileChiffre(
            titre: 'Résultat',
            valeur: Fcfa.formater(p.resultat),
            detail: _detailEvolution(p.evolutionResultatPct, p.resultat - p.resultatPrecedent),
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
              Text(_titreCarte(config), style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              BarresJours(
                points: _agreger(p.parJour, config.granularite),
                granularite: config.granularite,
              ),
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
    ];
  }

  Widget? _detailEvolution(int? pct, int difference) {
    if (pct == null) return null;
    final couleur = difference >= 0 ? Colors.green.shade700 : Colors.red.shade700;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        EtiquetteEvolution(pct),
        Text(
          '${difference >= 0 ? "+" : ""}${Fcfa.formater(difference)}',
          style: TextStyle(fontSize: 11, color: couleur),
        ),
      ],
    );
  }

  Widget _detailCharges(BuildContext context, Performance p) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (p.evolutionChargesPct != null) EtiquetteEvolution(p.evolutionChargesPct),
        Text(
          p.chargesNonAffectees > 0
              ? 'dont ${Fcfa.formater(p.chargesNonAffectees)} communes'
              : 'toutes affectées',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Chips de sélection de période
// ---------------------------------------------------------------------------

class _ChipsPeriode extends StatelessWidget {
  const _ChipsPeriode({
    required this.raccourcis,
    required this.selectionne,
    required this.modePersonnalise,
    required this.onRaccourci,
    required this.onPersonnalise,
  });

  final List<_Raccourci> raccourcis;
  final String? selectionne;
  final bool modePersonnalise;
  final void Function(String libelle, int jours) onRaccourci;
  final VoidCallback onPersonnalise;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final r in raccourcis) ...[
            ChoiceChip(
              label: Text(r.libelle),
              selected: selectionne == r.libelle,
              onSelected: (_) => onRaccourci(r.libelle, r.jours),
            ),
            const SizedBox(width: 6),
          ],
          ChoiceChip(
            label: const Text('Personnalisé'),
            selected: modePersonnalise,
            avatar: Icon(
              Icons.date_range,
              size: 16,
              color: modePersonnalise
                  ? Theme.of(context).colorScheme.onSecondaryContainer
                  : null,
            ),
            onSelected: (_) => onPersonnalise(),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bandeau d'info sur la période sélectionnée
// ---------------------------------------------------------------------------

class _InfoPeriode extends StatelessWidget {
  const _InfoPeriode({
    required this.config,
    required this.modeCompPerso,
    required this.onDefinirComparaison,
    required this.onReinit,
  });

  final ConfigPeriode config;
  final bool modeCompPerso;
  final VoidCallback onDefinirComparaison;
  final VoidCallback onReinit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${Dates.jourMois(config.debut)} → ${Dates.jourMois(config.fin)}  (${config.dureeJours} j)',
                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (modeCompPerso && config.debutComp != null && config.finComp != null)
                Text(
                  'vs ${Dates.jourMois(config.debutComp!)} → ${Dates.jourMois(config.finComp!)}',
                  style: small?.copyWith(color: theme.colorScheme.primary),
                )
              else
                Text('vs période précédente (auto)', style: small),
            ],
          ),
        ),
        if (modeCompPerso)
          TextButton.icon(
            icon: const Icon(Icons.close, size: 14),
            label: const Text('Réinit.'),
            onPressed: onReinit,
          )
        else
          TextButton.icon(
            icon: const Icon(Icons.compare_arrows, size: 14),
            label: const Text('Comparer'),
            onPressed: onDefinirComparaison,
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Carte par activité
// ---------------------------------------------------------------------------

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

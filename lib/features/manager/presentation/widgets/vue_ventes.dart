import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/analyses.dart';
import '../../domain/entities/ventes_entities.dart';
import '../controllers/manager_providers.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Vue Ventes — historique agrégé par granularité + sélecteur d'année
// ─────────────────────────────────────────────────────────────────────────────

class VueVentes extends ConsumerWidget {
  const VueVentes({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final granularite = ref.watch(granulariteVentesProvider);
    final annee = ref.watch(anneeVentesProvider);
    final periodes = ref.watch(ventesHistoriqueProvider);

    return Column(
      children: [
        _BarreControles(granularite: granularite, annee: annee),
        const Divider(height: 1),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => ref.invalidate(ventesHistoriqueProvider),
            child: periodes.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => _ErreurChargement(message: e.toString()),
              data: (liste) => liste.isEmpty
                  ? const _Vide()
                  : _TableauVentes(periodes: liste, granularite: granularite),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Barre de contrôles : onglets granularité + sélecteur année
// ─────────────────────────────────────────────────────────────────────────────

class _BarreControles extends ConsumerWidget {
  const _BarreControles({required this.granularite, required this.annee});
  final GranulariteVentes granularite;
  final int annee;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final large = MediaQuery.sizeOf(context).width >= 700;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Onglets granularité
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final g in GranulariteVentes.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(g.libelle),
                      selected: granularite == g,
                      onSelected: (_) =>
                          ref.read(granulariteVentesProvider.notifier).state = g,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Sélecteur d'année (masqué en mode "Année" car inutile)
          if (granularite != GranulariteVentes.annee)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Année précédente',
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      ref.read(anneeVentesProvider.notifier).state = annee - 1,
                ),
                Text(
                  '$annee',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Année suivante',
                  visualDensity: VisualDensity.compact,
                  onPressed: annee >= DateTime.now().year
                      ? null
                      : () =>
                          ref.read(anneeVentesProvider.notifier).state = annee + 1,
                ),
                if (large) ...[
                  const SizedBox(width: 16),
                  const _LegendeCouleurs(),
                ],
              ],
            ),
          if (large || granularite == GranulariteVentes.annee) const SizedBox(height: 2)
          else const _LegendeCouleurs(),
        ],
      ),
    );
  }
}

class _LegendeCouleurs extends StatelessWidget {
  const _LegendeCouleurs();

  @override
  Widget build(BuildContext context) => const Wrap(
        spacing: 16,
        children: [
          _PuceLegende(Neon.emeraude, 'Ventes'),
          _PuceLegende(Neon.crimson, 'Achats'),
          _PuceLegende(Neon.cyan, 'Marge nette'),
        ],
      );
}

class _PuceLegende extends StatelessWidget {
  const _PuceLegende(this.couleur, this.libelle);
  final Color couleur;
  final String libelle;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: couleur, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(libelle, style: const TextStyle(fontSize: 11, color: Neon.gris)),
        ],
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Tableau synthétique
// ─────────────────────────────────────────────────────────────────────────────

class _TableauVentes extends StatelessWidget {
  const _TableauVentes({required this.periodes, required this.granularite});
  final List<PeriodeVentes> periodes;
  final GranulariteVentes granularite;

  // Totaux pour la ligne de récapitulatif
  int get _totalVentes => periodes.fold(0, (s, p) => s + p.ventes);
  int get _totalAchats => periodes.fold(0, (s, p) => s + p.achats);
  int get _totalMarge => _totalVentes - _totalAchats;
  int get _totalCommandes => periodes.fold(0, (s, p) => s + p.nbCommandes);

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.sizeOf(context).width >= 700;

    final hPad = MediaQuery.sizeOf(context).width < 400 ? 8.0 : 12.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 24),
      children: [
        // KPIs récap
        _CarteKpis(
          ventes: _totalVentes,
          achats: _totalAchats,
          marge: _totalMarge,
          nbCommandes: _totalCommandes,
        ),
        const SizedBox(height: 10),
        // En-tête colonnes
        if (large) _EnTeteTableau(),
        // Lignes
        for (final p in periodes)
          _LignePeriode(
            periode: p,
            granularite: granularite,
            large: large,
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// KPIs récapitulatifs
// ─────────────────────────────────────────────────────────────────────────────

class _CarteKpis extends StatelessWidget {
  const _CarteKpis({
    required this.ventes,
    required this.achats,
    required this.marge,
    required this.nbCommandes,
  });
  final int ventes, achats, marge, nbCommandes;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 480;
    final sep = Container(width: 1, height: 44, color: Neon.bordure.withValues(alpha: 0.35));
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: narrow
            ? Column(children: [
                Row(children: [
                  _Kpi('Total ventes', Fcfa.formater(ventes), Neon.emeraude),
                  sep,
                  _Kpi('Total achats', Fcfa.formater(achats), Neon.crimson),
                ]),
                Divider(height: 14, color: Neon.bordure.withValues(alpha: 0.3)),
                Row(children: [
                  _Kpi('Marge nette', Fcfa.formater(marge),
                      marge >= 0 ? Neon.cyan : Neon.crimson),
                  sep,
                  _Kpi('Commandes', '$nbCommandes', Neon.ambre),
                ]),
              ])
            : Row(children: [
                _Kpi('Total ventes', Fcfa.formater(ventes), Neon.emeraude),
                const VerticalDivider(width: 20, indent: 4, endIndent: 4),
                _Kpi('Total achats', Fcfa.formater(achats), Neon.crimson),
                const VerticalDivider(width: 20, indent: 4, endIndent: 4),
                _Kpi('Marge nette', Fcfa.formater(marge),
                    marge >= 0 ? Neon.cyan : Neon.crimson),
                const VerticalDivider(width: 20, indent: 4, endIndent: 4),
                _Kpi('Commandes', '$nbCommandes', Neon.ambre),
              ]),
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi(this.libelle, this.valeur, this.couleur);
  final String libelle, valeur;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(valeur,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: couleur)),
            ),
            const SizedBox(height: 3),
            Text(libelle,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: Neon.gris)),
          ],
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// En-tête tableau (grand écran)
// ─────────────────────────────────────────────────────────────────────────────

class _EnTeteTableau extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Expanded(flex: 3, child: Text('Période', style: _styleEntete)),
            Expanded(flex: 2, child: Text('Ventes', style: _styleEntete, textAlign: TextAlign.end)),
            Expanded(flex: 2, child: Text('Achats', style: _styleEntete, textAlign: TextAlign.end)),
            Expanded(flex: 2, child: Text('Marge', style: _styleEntete, textAlign: TextAlign.end)),
            Expanded(flex: 1, child: Text('Cmds', style: _styleEntete, textAlign: TextAlign.end)),
          ],
        ),
      );
}

const _styleEntete = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w600,
  color: Neon.gris,
  letterSpacing: 0.5,
);

// ─────────────────────────────────────────────────────────────────────────────
// Ligne par période — cliquable pour voir le détail
// ─────────────────────────────────────────────────────────────────────────────

class _LignePeriode extends StatelessWidget {
  const _LignePeriode({
    required this.periode,
    required this.granularite,
    required this.large,
  });
  final PeriodeVentes periode;
  final GranulariteVentes granularite;
  final bool large;

  void _ouvrir(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _DetailPeriode(periode: periode, granularite: granularite),
      );

  @override
  Widget build(BuildContext context) {
    final margeColor = periode.marge >= 0 ? Neon.cyan : Neon.crimson;
    final gris = periode.sansActivite;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: periode.sansActivite
              ? Colors.transparent
              : Neon.bordure.withValues(alpha: 0.4),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: gris ? null : () => _ouvrir(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: large ? _contenuLarge(margeColor, gris) : _contenuCompact(margeColor, gris),
        ),
      ),
    );
  }

  Widget _contenuLarge(Color margeColor, bool gris) => Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              periode.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: gris ? Neon.gris : null,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              Fcfa.formater(periode.ventes),
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: gris ? Neon.gris : Neon.emeraude,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              Fcfa.formater(periode.achats),
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                color: gris ? Neon.gris : Neon.crimson.withValues(alpha: 0.85),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              Fcfa.formater(periode.marge),
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: gris ? Neon.gris : margeColor,
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              '${periode.nbCommandes}',
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                color: gris ? Neon.gris : Neon.ambre,
              ),
            ),
          ),
        ],
      );

  Widget _contenuCompact(Color margeColor, bool gris) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  periode.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: gris ? Neon.gris : null,
                  ),
                ),
              ),
              if (!gris) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Neon.ambre.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Neon.ambre.withValues(alpha: 0.25)),
                  ),
                  child: Text(
                    '${periode.nbCommandes} cmd${periode.nbCommandes > 1 ? 's' : ''}',
                    style: const TextStyle(
                        fontSize: 10, color: Neon.ambre, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward_ios, size: 11, color: Neon.gris),
              ],
            ],
          ),
          if (!gris) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _PuceMontant(Neon.emeraude, 'Ventes', periode.ventes)),
                Container(width: 1, height: 28, color: Neon.bordure.withValues(alpha: 0.4)),
                Expanded(child: _PuceMontant(Neon.crimson, 'Achats', periode.achats)),
                Container(width: 1, height: 28, color: Neon.bordure.withValues(alpha: 0.4)),
                Expanded(child: _PuceMontant(margeColor, 'Marge', periode.marge, gras: true)),
              ],
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Text('Aucune activité',
                  style: TextStyle(fontSize: 11, color: Neon.gris)),
            ),
        ],
      );
}

class _PuceMontant extends StatelessWidget {
  const _PuceMontant(this.couleur, this.libelle, this.montant, {this.gras = false});
  final Color couleur;
  final String libelle;
  final int montant;
  final bool gras;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(libelle,
                style: const TextStyle(
                    fontSize: 10, color: Neon.gris, fontWeight: FontWeight.w500)),
            const SizedBox(height: 1),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                Fcfa.formater(montant),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: gras ? FontWeight.w700 : FontWeight.w600,
                  color: couleur,
                ),
              ),
            ),
          ],
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Détail d'une période (bottom sheet)
// ─────────────────────────────────────────────────────────────────────────────

class _DetailPeriode extends ConsumerStatefulWidget {
  const _DetailPeriode({required this.periode, required this.granularite});
  final PeriodeVentes periode;
  final GranulariteVentes granularite;

  @override
  ConsumerState<_DetailPeriode> createState() => _DetailPeriodeState();
}

class _DetailPeriodeState extends ConsumerState<_DetailPeriode> {
  AsyncValue<Analyses> _analyses = const AsyncLoading();

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final debut = widget.periode.dateDebut;
    final fin = _calculerFin(debut);
    try {
      final a = await ref.read(managerRepositoryProvider).analyses(debut, fin);
      if (mounted) setState(() => _analyses = AsyncData(a));
    } catch (e, st) {
      if (mounted) setState(() => _analyses = AsyncError(e, st));
    }
  }

  DateTime _calculerFin(DateTime debut) {
    // debut est toujours UTC (parsé avec T00:00:00Z) → on reste en UTC
    return switch (widget.granularite) {
      GranulariteVentes.jour      => debut.add(const Duration(days: 1)),
      GranulariteVentes.semaine   => debut.add(const Duration(days: 7)),
      GranulariteVentes.mois      => DateTime.utc(debut.year, debut.month + 1),
      GranulariteVentes.trimestre => DateTime.utc(debut.year, debut.month + 3),
      GranulariteVentes.annee     => DateTime.utc(debut.year + 1),
    };
  }

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (_, ctrl) => ListView(
          controller: ctrl,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            // Titre
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                widget.periode.label,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            // KPIs de la période
            _RecapPeriode(periode: widget.periode),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 8),
            const Text('Détail des commandes',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Neon.gris)),
            const SizedBox(height: 10),
            // Analyses chargées
            _analyses.when(
              loading: () => const Center(
                  child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator())),
              error: (e, _) => Text('Erreur : $e',
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
              data: (a) => _ListeCommandes(analyses: a, achats: widget.periode.achats),
            ),
          ],
        ),
      );
}

class _RecapPeriode extends StatelessWidget {
  const _RecapPeriode({required this.periode});
  final PeriodeVentes periode;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          _TuileRecap('Ventes', Fcfa.formater(periode.ventes), Neon.emeraude),
          const SizedBox(width: 8),
          _TuileRecap('Achats', Fcfa.formater(periode.achats), Neon.crimson),
          const SizedBox(width: 8),
          _TuileRecap(
            'Marge nette',
            Fcfa.formater(periode.marge),
            periode.marge >= 0 ? Neon.cyan : Neon.crimson,
          ),
        ],
      );
}

class _TuileRecap extends StatelessWidget {
  const _TuileRecap(this.libelle, this.valeur, this.couleur);
  final String libelle, valeur;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: couleur.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: couleur.withValues(alpha: 0.3)),
          ),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(valeur,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: couleur)),
              ),
              const SizedBox(height: 2),
              Text(libelle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, color: Neon.gris)),
            ],
          ),
        ),
      );
}

/// Détail complet d'une période : résumé KPIs, CA par catégorie,
/// articles vendus par catégorie, ventilation par serveuse.
class _ListeCommandes extends StatelessWidget {
  const _ListeCommandes({required this.analyses, required this.achats});
  final Analyses analyses;
  final int achats; // achats du tableau (depuis PeriodeVentes)

  @override
  Widget build(BuildContext context) {
    if (analyses.nbCommandes == 0) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('Aucune commande sur cette période.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Neon.gris)),
      );
    }

    final parCategorie = analyses.topParActivite(analyses.produits.length);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Résumé global ───────────────────────────────────────────────────
        _RangeeInfo(Icons.shopping_bag_outlined,
            'Commandes', '${analyses.nbCommandes}'),
        _RangeeInfo(Icons.storefront_outlined,
            'CA total', Fcfa.formater(analyses.ca)),
        _RangeeInfo(Icons.shopping_cart_outlined,
            'Achats / dépenses', Fcfa.formater(achats)),
        _RangeeInfo(
          Icons.trending_up,
          'Marge nette',
          Fcfa.formater(analyses.ca - achats),
          couleur: (analyses.ca - achats) >= 0 ? Neon.cyan : Neon.crimson,
        ),
        if (analyses.nbAnnulees > 0)
          _RangeeInfo(Icons.cancel_outlined, 'Annulées',
              '${analyses.nbAnnulees} · ${Fcfa.formater(analyses.montantAnnule)}',
              couleur: Neon.crimson),

        // ── CA par catégorie ────────────────────────────────────────────────
        if (parCategorie.isNotEmpty) ...[
          const SizedBox(height: 16),
          const _TitreSection('CA par catégorie'),
          const SizedBox(height: 6),
          for (final entry in parCategorie.entries) ...[
            _CarteCategorie(
              categorie: entry.key,
              produits: entry.value,
              caTotal: entry.value.fold(0, (s, p) => s + p.ca),
              caGlobal: analyses.ca,
            ),
            const SizedBox(height: 6),
          ],
        ],

        // ── Par serveuse ────────────────────────────────────────────────────
        if (analyses.personnel.isNotEmpty) ...[
          const SizedBox(height: 8),
          const _TitreSection('Par serveuse'),
          const SizedBox(height: 6),
          for (final m in analyses.personnel)
            _RangeeInfo(
              Icons.person_outline,
              m.nom,
              '${m.nbCommandes} cmd · ${Fcfa.formater(m.ca)}',
            ),
        ],
      ],
    );
  }
}

class _TitreSection extends StatelessWidget {
  const _TitreSection(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Text(texte,
      style: const TextStyle(
          fontSize: 12, fontWeight: FontWeight.w700, color: Neon.gris, letterSpacing: 0.5));
}

/// Carte repliable d'une catégorie avec ses articles.
class _CarteCategorie extends StatefulWidget {
  const _CarteCategorie({
    required this.categorie,
    required this.produits,
    required this.caTotal,
    required this.caGlobal,
  });
  final String categorie;
  final List<ProduitAnalyse> produits;
  final int caTotal;
  final int caGlobal;

  @override
  State<_CarteCategorie> createState() => _CarteCategorieState();
}

class _CarteCategorieState extends State<_CarteCategorie> {
  bool _ouvert = false;

  double get _part => widget.caGlobal == 0
      ? 0
      : widget.caTotal / widget.caGlobal;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Neon.carte,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Neon.bordure.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            // En-tête catégorie (toujours visible)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _ouvert = !_ouvert),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(widget.categorie,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                    // Barre de part de CA
                    SizedBox(
                      width: 60,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${(_part * 100).round()}%',
                            style: const TextStyle(fontSize: 10, color: Neon.gris),
                          ),
                          const SizedBox(height: 2),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: _part,
                              minHeight: 4,
                              backgroundColor: Neon.bordure.withValues(alpha: 0.3),
                              valueColor:
                                  const AlwaysStoppedAnimation<Color>(Neon.emeraude),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(Fcfa.formater(widget.caTotal),
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Neon.emeraude)),
                    const SizedBox(width: 4),
                    Icon(
                      _ouvert ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                      color: Neon.gris,
                    ),
                  ],
                ),
              ),
            ),
            // Détail articles (visible si déplié)
            if (_ouvert) ...[
              const Divider(height: 1, indent: 12, endIndent: 12),
              for (final p in widget.produits)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(p.produit,
                            style: const TextStyle(fontSize: 12)),
                      ),
                      Text('×${p.quantite}',
                          style: const TextStyle(
                              fontSize: 11, color: Neon.ambre)),
                      const SizedBox(width: 12),
                      Text(Fcfa.formater(p.ca),
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Neon.emeraude)),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
            ],
          ],
        ),
      );
}

class _RangeeInfo extends StatelessWidget {
  const _RangeeInfo(this.icone, this.libelle, this.valeur, {this.couleur});
  final IconData icone;
  final String libelle, valeur;
  final Color? couleur;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(icone, size: 16, color: Neon.gris),
            const SizedBox(width: 8),
            Expanded(child: Text(libelle, style: const TextStyle(fontSize: 13, color: Neon.gris))),
            Text(valeur,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: couleur)),
          ],
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// États vides / erreur
// ─────────────────────────────────────────────────────────────────────────────

class _Vide extends StatelessWidget {
  const _Vide();

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bar_chart_outlined, size: 48, color: Neon.gris),
              SizedBox(height: 16),
              Text('Aucune donnée pour cette période.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Neon.gris)),
            ],
          ),
        ),
      );
}

class _ErreurChargement extends StatelessWidget {
  const _ErreurChargement({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline,
                  size: 36, color: Theme.of(context).colorScheme.error),
              const SizedBox(height: 12),
              Text(message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontSize: 13)),
            ],
          ),
        ),
      );
}

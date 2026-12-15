import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../../domain/entities/pilotage_suggestions.dart';
import '../controllers/manager_providers.dart';
import '../controllers/pilotage_suggestions_providers.dart';

String _pct(double v) => '${v.toStringAsFixed(v.truncateToDouble() == v ? 0 : 1)} %';

// ═════════════════════════════════════════════════════════════════════════════
// Onglet « Ventes suggérées » : entonnoir, CA additionnel, panier moyen, A/B
// ═════════════════════════════════════════════════════════════════════════════

class VueVentesSuggerees extends ConsumerWidget {
  const VueVentesSuggerees({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jours = ref.watch(periodeVentesSuggereesProvider);
    final etat = ref.watch(tableauVentesSuggereesProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(tableauVentesSuggereesProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text("Aujourd'hui")),
              ButtonSegment(value: 7, label: Text('7 jours')),
              ButtonSegment(value: 30, label: Text('30 jours')),
            ],
            selected: {jours},
            showSelectedIcon: false,
            onSelectionChanged: (s) =>
                ref.read(periodeVentesSuggereesProvider.notifier).state = s.first,
          ),
          const SizedBox(height: 16),
          ...etat.when(
            loading: () => const [
              Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (e, _) => [
              _Message(
                icone: Icons.error_outline,
                texte: '$e',
                action: TextButton(
                  onPressed: () => ref.invalidate(tableauVentesSuggereesProvider),
                  child: const Text('Réessayer'),
                ),
              ),
            ],
            data: (t) => _contenu(t),
          ),
        ],
      ),
    );
  }

  List<Widget> _contenu(TableauVentesSuggerees t) {
    if (t.nbAffiches == 0 && t.nbAcceptees == 0) {
      return const [
        _Message(
          icone: Icons.insights_outlined,
          texte: 'Aucune suggestion affichée sur la période.\n'
              'Les chiffres apparaîtront dès les premières prises de commande.',
        ),
      ];
    }
    final ecartPanier = t.panierMoyenSans > 0
        ? (t.panierMoyenAvec - t.panierMoyenSans) * 100 / t.panierMoyenSans
        : null;
    return [
      // ── Entonnoir ──────────────────────────────────────────────────────
      const _Titre('ENTONNOIR'),
      _Carte(
        child: Column(
          children: [
            _BarreEntonnoir(
              label: 'Affichées',
              valeur: t.nbAffiches,
              max: t.nbAffiches,
              couleur: Neon.gris,
              detail: t.nbAffichesCombo > 0 ? '${t.nbAffichesCombo} menus' : null,
            ),
            _BarreEntonnoir(
              label: 'Acceptées',
              valeur: t.nbAcceptees,
              max: t.nbAffiches,
              couleur: Neon.cyan,
              detail: _pct(t.tauxAcceptationPercent),
            ),
            _BarreEntonnoir(
              label: 'Encaissées',
              valeur: t.nbEncaissees,
              max: t.nbAffiches,
              couleur: Neon.emeraude,
              detail: _pct(t.tauxEncaissementPercent),
            ),
            if (t.nbAnnulees > 0 || t.nbRefus > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${t.nbRefus} refus · ${t.nbAnnulees} annulée${t.nbAnnulees > 1 ? 's' : ''} après acceptation',
                  style: TextStyle(color: Neon.gris, fontSize: 11),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),

      // ── Chiffre d'affaires ─────────────────────────────────────────────
      const _Titre("CHIFFRE D'AFFAIRES"),
      Row(
        children: [
          Expanded(
            child: _Tuile(
              label: 'CA additionnel',
              valeur: Fcfa.formater(t.caAdditionnelCfa),
              sous: '${_pct(t.partCaSuggestionsPercent)} du CA',
              couleur: Neon.emeraude,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Tuile(
              label: 'Commissions versées',
              valeur: Fcfa.formater(t.commissionsVerseesCfa),
              sous: '+${Fcfa.formater(t.commissionsAttenteCfa)} en attente',
              couleur: Neon.ambre,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: _Tuile(
              label: 'Panier moyen avec suggestion',
              valeur: Fcfa.formater(t.panierMoyenAvec),
              sous: '${t.nbCmdAvec} commandes',
              couleur: Neon.cyan,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Tuile(
              label: 'Panier moyen sans',
              valeur: Fcfa.formater(t.panierMoyenSans),
              sous: ecartPanier == null
                  ? '${t.nbCmdSans} commandes'
                  : '${ecartPanier >= 0 ? '+' : ''}${ecartPanier.toStringAsFixed(0)} % d\'écart',
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),

      // ── A/B test ───────────────────────────────────────────────────────
      const _Titre('A/B TEST (GROUPE TÉMOIN SANS SUGGESTION)'),
      _Carte(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _Valeur(
                    label: 'Groupe test',
                    valeur: Fcfa.formater(t.panierMoyenTest),
                    sous: '${t.nbCmdTest} cmd',
                  ),
                ),
                Expanded(
                  child: _Valeur(
                    label: 'Groupe témoin',
                    valeur: Fcfa.formater(t.panierMoyenControle),
                    sous: '${t.nbCmdControle} cmd',
                  ),
                ),
                Expanded(
                  child: _Valeur(
                    label: 'Uplift',
                    valeur: t.upliftAbPercent == null
                        ? '—'
                        : '${t.upliftAbPercent! >= 0 ? '+' : ''}${_pct(t.upliftAbPercent!)}',
                    couleur: (t.upliftAbPercent ?? 0) >= 0 ? Neon.emeraude : Neon.crimson,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              t.upliftAbPercent == null
                  ? 'Il faut au moins 5 commandes témoins pour calculer l\'uplift.'
                  : 'Mesure causale : écart de panier moyen entre les commandes avec '
                      'et sans moteur (tirage aléatoire).',
              style: TextStyle(color: Neon.gris, fontSize: 11),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),

      // ── Par tranche horaire ────────────────────────────────────────────
      if (t.parTranche.any((p) => p.affiches > 0)) ...[
        const _Titre('CONVERSION PAR TRANCHE HORAIRE'),
        _Carte(
          child: Column(
            children: [
              for (final p in t.parTranche.where((p) => p.affiches > 0))
                _BarreEntonnoir(
                  label: p.libelle,
                  valeur: p.encaissees,
                  max: p.affiches,
                  couleur: Neon.emeraude,
                  detail: '${p.encaissees}/${p.affiches} · ${_pct(p.tauxPercent)}',
                  afficherValeur: false,
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],

      // ── Meilleures paires ──────────────────────────────────────────────
      if (t.topPaires.isNotEmpty) ...[
        const _Titre('PAIRES ARTICLE → SUGGESTION'),
        _Carte(
          child: Column(
            children: [
              for (final p in t.topPaires)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${p.declencheurNom} → ${p.produitNom}',
                          style: TextStyle(color: Neon.texte, fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${p.encaissees}/${p.affiches} · ${_pct(p.tauxPercent)}',
                        style: TextStyle(
                          color: p.tauxPercent >= 20 ? Neon.emeraude : Neon.gris,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],

      // ── Employés ───────────────────────────────────────────────────────
      if (t.topEmployes.isNotEmpty) ...[
        const _Titre('PAR EMPLOYÉ'),
        _Carte(
          child: Column(
            children: [
              for (final e in t.topEmployes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.nom.isEmpty ? '—' : e.nom,
                                style: TextStyle(
                                    color: Neon.texte, fontSize: 13, fontWeight: FontWeight.w600)),
                            Text(
                              '${e.encaissees} vendue${e.encaissees > 1 ? 's' : ''} sur ${e.affiches} proposée${e.affiches > 1 ? 's' : ''}'
                              ' · ${Fcfa.formater(e.ventesCfa)}',
                              style: TextStyle(color: Neon.gris, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      Text('+${Fcfa.formater(e.commissionsCfa)}',
                          style: const TextStyle(
                              color: Neon.emeraude, fontSize: 12, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    ];
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Onglet « Boosts & réglages »
// ═════════════════════════════════════════════════════════════════════════════

class VueBoostsReglages extends ConsumerWidget {
  const VueBoostsReglages({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boosts = ref.watch(boostsSuggestionProvider);
    final params = ref.watch(parametresSuggestionProvider);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(child: _Titre('BOOSTS DE COMMISSION')),
            TextButton.icon(
              onPressed: () => _nouveauBoost(context, ref),
              icon: const Icon(Icons.bolt_rounded, size: 18),
              label: const Text('Nouveau boost'),
            ),
          ],
        ),
        boosts.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => _Message(icone: Icons.error_outline, texte: '$e'),
          data: (liste) => liste.isEmpty
              ? const _Message(
                  icone: Icons.bolt_outlined,
                  texte: 'Aucun boost en cours.\nBoostez un article à forte marge, '
                      'une nouveauté ou un produit à écouler.',
                )
              : Column(children: [for (final b in liste) _CarteBoost(boost: b)]),
        ),
        const SizedBox(height: 20),
        const _Titre('RÉGLAGES DU MOTEUR'),
        params.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => _Message(icone: Icons.error_outline, texte: '$e'),
          data: (p) => _FormReglages(initial: p),
        ),
      ],
    );
  }

  Future<void> _nouveauBoost(BuildContext context, WidgetRef ref) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Neon.carte,
      builder: (_) => const _FormBoost(),
    );
    if (ok == true) ref.invalidate(boostsSuggestionProvider);
  }
}

final _formatFin = DateFormat('dd/MM HH:mm', 'fr');

class _CarteBoost extends ConsumerWidget {
  const _CarteBoost({required this.boost});
  final BoostSuggestion boost;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = boost;
    final bonus = [
      if (b.bonusPercent > 0) '+${_pct(b.bonusPercent)}',
      if (b.bonusCfa > 0) '+${Fcfa.formater(b.bonusCfa)}',
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: b.actif ? Neon.ambre.withValues(alpha: 0.4) : Neon.bordure),
      ),
      child: Row(
        children: [
          Icon(Icons.bolt_rounded, color: b.actif ? Neon.ambre : Neon.gris),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.produitNom,
                    style: TextStyle(
                        color: Neon.texte, fontSize: 13, fontWeight: FontWeight.w700)),
                Text(
                  '${b.motifLibelle} · ${bonus.isEmpty ? 'priorité' : bonus} · '
                  '${b.actif ? 'jusqu\'au ${_formatFin.format(b.fin)}' : 'terminé'}'
                  ' · marge ${Fcfa.formater(b.margeCfa)}',
                  style: TextStyle(color: Neon.gris, fontSize: 11),
                ),
              ],
            ),
          ),
          if (b.actif)
            IconButton(
              tooltip: 'Arrêter le boost',
              icon: const Icon(Icons.stop_circle_outlined, color: Neon.crimson),
              onPressed: () async {
                try {
                  await ref.read(pilotageSuggestionsRepositoryProvider).arreterBoost(b.id);
                  ref.invalidate(boostsSuggestionProvider);
                } on Failure catch (f) {
                  if (context.mounted) _erreur(context, f.message);
                }
              },
            ),
        ],
      ),
    );
  }
}

class _FormBoost extends ConsumerStatefulWidget {
  const _FormBoost();

  @override
  ConsumerState<_FormBoost> createState() => _FormBoostState();
}

class _FormBoostState extends ConsumerState<_FormBoost> {
  String? _produitId;
  String _motif = 'marge';
  final _pourcent = TextEditingController(text: '5');
  final _fcfa = TextEditingController(text: '0');
  int _duree = 24;
  bool _envoi = false;

  @override
  void dispose() {
    _pourcent.dispose();
    _fcfa.dispose();
    super.dispose();
  }

  Future<void> _valider() async {
    if (_produitId == null) return;
    setState(() => _envoi = true);
    try {
      await ref.read(pilotageSuggestionsRepositoryProvider).creerBoost(
            produitId: _produitId!,
            motif: _motif,
            bonusPercent: double.tryParse(_pourcent.text.replaceAll(',', '.')) ?? 0,
            bonusCfa: int.tryParse(_fcfa.text) ?? 0,
            dureeHeures: _duree,
          );
      if (mounted) Navigator.of(context).pop(true);
    } on Failure catch (f) {
      if (mounted) {
        setState(() => _envoi = false);
        _erreur(context, f.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalogue = ref.watch(catalogueProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Nouveau boost de commission',
              style: TextStyle(color: Neon.texte, fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            "L'article remonte en priorité dans les suggestions et la commission "
            'est majorée pendant la durée choisie (toujours plafonnée par la marge).',
            style: TextStyle(color: Neon.gris, fontSize: 12),
          ),
          const SizedBox(height: 16),
          catalogue.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('$e', style: const TextStyle(color: Neon.crimson)),
            data: (acts) => _ChoixProduit(
              activites: acts,
              valeur: _produitId,
              onChanged: (v) => setState(() => _produitId = v),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _motif,
            decoration: const InputDecoration(labelText: 'Motif'),
            dropdownColor: Neon.carte,
            items: const [
              DropdownMenuItem(value: 'marge', child: Text('Forte marge')),
              DropdownMenuItem(value: 'nouveau', child: Text('Nouveauté')),
              DropdownMenuItem(value: 'destockage', child: Text('Déstockage')),
              DropdownMenuItem(value: 'autre', child: Text('Autre')),
            ],
            onChanged: (v) => setState(() => _motif = v ?? 'marge'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _pourcent,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Bonus (%)', suffixText: '%'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _fcfa,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Bonus fixe', suffixText: 'FCFA'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _duree,
            decoration: const InputDecoration(labelText: 'Durée'),
            dropdownColor: Neon.carte,
            items: const [
              DropdownMenuItem(value: 4, child: Text('4 heures (un service)')),
              DropdownMenuItem(value: 24, child: Text('24 heures')),
              DropdownMenuItem(value: 72, child: Text('3 jours')),
              DropdownMenuItem(value: 168, child: Text('7 jours')),
            ],
            onChanged: (v) => setState(() => _duree = v ?? 24),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _produitId == null || _envoi ? null : _valider,
            icon: const Icon(Icons.bolt_rounded),
            label: const Text('Lancer le boost'),
          ),
        ],
      ),
    );
  }
}

class _ChoixProduit extends StatelessWidget {
  const _ChoixProduit({required this.activites, required this.valeur, required this.onChanged});
  final List<ActiviteCatalogue> activites;
  final String? valeur;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: valeur,
      isExpanded: true,
      dropdownColor: Neon.carte,
      decoration: const InputDecoration(labelText: 'Article à booster'),
      items: [
        for (final act in activites)
          for (final art in act.articles)
            DropdownMenuItem(
              value: art.id,
              child: Text('${act.icone} ${art.nom}', overflow: TextOverflow.ellipsis),
            ),
      ],
      onChanged: onChanged,
    );
  }
}

class _FormReglages extends ConsumerStatefulWidget {
  const _FormReglages({required this.initial});
  final ParametresSuggestion initial;

  @override
  ConsumerState<_FormReglages> createState() => _FormReglagesState();
}

class _FormReglagesState extends ConsumerState<_FormReglages> {
  late final _objectif = TextEditingController(text: '${widget.initial.objectifJournalierCfa}');
  late final _margeMin = TextEditingController(text: '${widget.initial.margeMinCfa}');
  late final _commCombo =
      TextEditingController(text: widget.initial.comboCommissionPercent.toStringAsFixed(0));
  late double _ab = widget.initial.abControlePercent.toDouble();
  late bool _combos = widget.initial.combosActifs;
  bool _envoi = false;

  @override
  void dispose() {
    _objectif.dispose();
    _margeMin.dispose();
    _commCombo.dispose();
    super.dispose();
  }

  Future<void> _enregistrer() async {
    setState(() => _envoi = true);
    final p = widget.initial.copierAvec(
      objectifJournalierCfa: int.tryParse(_objectif.text),
      margeMinCfa: int.tryParse(_margeMin.text),
      comboCommissionPercent: double.tryParse(_commCombo.text.replaceAll(',', '.')),
      abControlePercent: _ab.round(),
      combosActifs: _combos,
    );
    try {
      await ref.read(pilotageSuggestionsRepositoryProvider).enregistrerParametres(p);
      ref.invalidate(parametresSuggestionProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Réglages enregistrés'), backgroundColor: Neon.emeraude),
        );
      }
    } on Failure catch (f) {
      if (mounted) _erreur(context, f.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Carte(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _objectif,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Objectif journalier de commission par serveuse',
              suffixText: 'FCFA',
              helperText: '0 = pas d\'objectif affiché',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _commCombo,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Commission menu', suffixText: '%'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _margeMin,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'Marge nette min.', suffixText: 'FCFA'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _combos,
            onChanged: (v) => setState(() => _combos = v),
            title: Text('Menus intelligents (plat + accompagnement + boisson)',
                style: TextStyle(color: Neon.texte, fontSize: 13)),
          ),
          Text('Groupe témoin A/B : ${_ab.round()} % des commandes sans suggestion',
              style: TextStyle(color: Neon.texte, fontSize: 13)),
          Slider(
            value: _ab,
            max: 50,
            divisions: 10,
            label: '${_ab.round()} %',
            onChanged: (v) => setState(() => _ab = v),
          ),
          Text(
            'Le groupe témoin sert à mesurer l\'impact réel du moteur. '
            '10 % est un bon compromis ; 0 % désactive la mesure.',
            style: TextStyle(color: Neon.gris, fontSize: 11),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _envoi ? null : _enregistrer,
            child: const Text('Enregistrer les réglages'),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Petits composants
// ─────────────────────────────────────────────────────────────────────────────

void _erreur(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), backgroundColor: Neon.crimson),
  );
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(texte,
            style: TextStyle(
                color: Neon.gris, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
      );
}

class _Carte extends StatelessWidget {
  const _Carte({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Neon.carteHaute,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Neon.bordure),
        ),
        child: child,
      );
}

class _Tuile extends StatelessWidget {
  const _Tuile({required this.label, required this.valeur, this.sous, this.couleur});
  final String label;
  final String valeur;
  final String? sous;
  final Color? couleur;

  @override
  Widget build(BuildContext context) =>
      _Carte(child: _Valeur(label: label, valeur: valeur, sous: sous, couleur: couleur));
}

class _Valeur extends StatelessWidget {
  const _Valeur({required this.label, required this.valeur, this.sous, this.couleur});
  final String label;
  final String valeur;
  final String? sous;
  final Color? couleur;
  Color get _coul => couleur ?? Neon.texte;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: Neon.gris, fontSize: 11)),
          const SizedBox(height: 4),
          Text(valeur,
              style: TextStyle(color: _coul, fontSize: 17, fontWeight: FontWeight.w800)),
          if (sous != null)
            Text(sous!, style: TextStyle(color: Neon.gris, fontSize: 11)),
        ],
      );
}

class _BarreEntonnoir extends StatelessWidget {
  const _BarreEntonnoir({
    required this.label,
    required this.valeur,
    required this.max,
    required this.couleur,
    this.detail,
    this.afficherValeur = true,
  });
  final String label;
  final int valeur;
  final int max;
  final Color couleur;
  final String? detail;
  final bool afficherValeur;

  @override
  Widget build(BuildContext context) {
    final ratio = max > 0 ? (valeur / max).clamp(0.0, 1.0) : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  afficherValeur ? '$label · $valeur' : label,
                  style: TextStyle(color: Neon.texte, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              if (detail != null)
                Text(detail!, style: TextStyle(color: couleur, fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 8,
              backgroundColor: Neon.bordure,
              color: couleur,
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icone, required this.texte, this.action});
  final IconData icone;
  final String texte;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            Icon(icone, size: 40, color: Neon.gris),
            const SizedBox(height: 10),
            Text(texte,
                style: TextStyle(color: Neon.gris, fontSize: 13),
                textAlign: TextAlign.center),
            if (action != null) action!,
          ],
        ),
      );
}

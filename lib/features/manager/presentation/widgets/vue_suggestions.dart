import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../../domain/entities/suggestion_manager_entities.dart';
import '../controllers/manager_providers.dart';
import 'vue_pilotage_suggestions.dart';
import '../../../serveuse/presentation/widgets/vue_top_suggestions.dart';

class VueSuggestions extends ConsumerStatefulWidget {
  const VueSuggestions({super.key});

  @override
  ConsumerState<VueSuggestions> createState() => _VueSuggestionsState();
}

class _VueSuggestionsState extends ConsumerState<VueSuggestions>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TabBar(
          controller: _tabs,
          labelColor: Neon.emeraude,
          unselectedLabelColor: Neon.gris,
          indicatorColor: Neon.emeraude,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: const [
            Tab(text: 'Ventes suggérées'),
            Tab(text: 'Règles & Commissions'),
            Tab(text: 'Performances'),
            Tab(text: 'Vitrine Top'),
            Tab(text: 'Boosts & Réglages'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: const [
              VueVentesSuggerees(),
              _OngletRegles(),
              _OngletPerformances(),
              VueTopSuggestions(),
              VueBoostsReglages(),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Onglet 1 : Règles & Commissions
// ─────────────────────────────────────────────────────────────────────────────

class _OngletRegles extends ConsumerWidget {
  const _OngletRegles();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(suggestionReglesProvider);
    return etat.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => _Erreur(message: '$e', onRetry: () => ref.invalidate(suggestionReglesProvider)),
      data: (regles) => _ListeRegles(regles: regles),
    );
  }
}

class _ListeRegles extends ConsumerWidget {
  const _ListeRegles({required this.regles});
  final List<SuggestionRegle> regles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Stack(
      children: [
        regles.isEmpty
            ? const _Vide(
                icone: Icons.psychology_outlined,
                texte: 'Aucune règle configurée',
                sousTexte: 'Les suggestions sont calculées automatiquement\n'
                    'selon les commandes passées.',
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                itemCount: regles.length,
                separatorBuilder: (_, __) =>
                    Divider(height: 1, color: Neon.bordure, indent: 56),
                itemBuilder: (_, i) => _CarteRegle(regle: regles[i]),
              ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            backgroundColor: Neon.emeraude,
            foregroundColor: Colors.black,
            icon: const Icon(Icons.add),
            label: const Text('Nouvelle règle'),
            onPressed: () => _ouvrirFormulaire(context, ref),
          ),
        ),
      ],
    );
  }

  void _ouvrirFormulaire(BuildContext context, WidgetRef ref, [SuggestionRegle? regle]) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Neon.carte,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _FormRegle(regle: regle),
    );
  }
}

class _CarteRegle extends ConsumerWidget {
  const _CarteRegle({required this.regle});
  final SuggestionRegle regle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: regle.actif
              ? Neon.emeraude.withValues(alpha: 0.14)
              : Neon.gris.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.psychology_outlined,
          color: regle.actif ? Neon.emeraude : Neon.gris,
          size: 20,
        ),
      ),
      title: Text(
        regle.produitSuggereNom,
        style: TextStyle(
          color: regle.actif ? Neon.texte : Neon.gris,
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Si : ${regle.declencheurLabel}',
            style: TextStyle(color: Neon.gris, fontSize: 12),
          ),
          if (regle.aCommission)
            Text(
              regle.commissionMontantCfa > 0
                  ? '+ ${Fcfa.formater(regle.commissionMontantCfa)}'
                  : '+ ${regle.commissionPercent.toStringAsFixed(1)} %',
              style: const TextStyle(
                color: Neon.emeraude,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (!regle.actif)
            Text('Désactivée',
                style: TextStyle(color: Neon.gris, fontSize: 11)),
        ],
      ),
      trailing: PopupMenuButton<_ActionRegle>(
        icon: Icon(Icons.more_vert, color: Neon.gris),
        color: Neon.carteHaute,
        onSelected: (action) => _traiter(context, ref, action),
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: _ActionRegle.modifier,
            child: Row(children: [
              Icon(Icons.edit_outlined, size: 18),
              SizedBox(width: 10),
              Text('Modifier'),
            ]),
          ),
          PopupMenuItem(
            value: _ActionRegle.basculerActif,
            child: Row(children: [
              Icon(regle.actif ? Icons.pause_outlined : Icons.play_arrow_outlined, size: 18),
              const SizedBox(width: 10),
              Text(regle.actif ? 'Désactiver' : 'Activer'),
            ]),
          ),
          const PopupMenuItem(
            value: _ActionRegle.supprimer,
            child: Row(children: [
              Icon(Icons.delete_outline, size: 18, color: Neon.crimson),
              SizedBox(width: 10),
              Text('Supprimer', style: TextStyle(color: Neon.crimson)),
            ]),
          ),
        ],
      ),
    );
  }

  void _traiter(BuildContext context, WidgetRef ref, _ActionRegle action) async {
    final actions = ref.read(actionsManagerProvider);
    switch (action) {
      case _ActionRegle.modifier:
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          backgroundColor: Neon.carte,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          builder: (_) => _FormRegle(regle: regle),
        );
      case _ActionRegle.basculerActif:
        await actions.enregistrerSuggestionRegle(FicheSuggestionRegle(
          id: regle.id,
          produitDeclencheurId: regle.produitDeclencheurId,
          activiteDeclencheurId: regle.activiteDeclencheurId,
          produitSuggereId: regle.produitSuggereId,
          libelle: regle.libelle,
          commissionPercent: regle.commissionPercent,
          commissionMontantCfa: regle.commissionMontantCfa,
          priorite: regle.priorite,
          actif: !regle.actif,
        ));
      case _ActionRegle.supprimer:
        final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            backgroundColor: Neon.carte,
            title: Text('Supprimer la règle ?',
                style: TextStyle(color: Neon.texte)),
            content: Text(
              '« ${regle.produitSuggereNom} » ne sera plus suggéré.',
              style: TextStyle(color: Neon.gris),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annuler'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Neon.crimson),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Supprimer'),
              ),
            ],
          ),
        );
        if (ok == true && context.mounted) {
          try {
            await actions.supprimerSuggestionRegle(regle.id);
          } on Failure catch (f) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(f.message), backgroundColor: Neon.crimson),
              );
            }
          }
        }
    }
  }
}

enum _ActionRegle { modifier, basculerActif, supprimer }

// ─────────────────────────────────────────────────────────────────────────────
// Formulaire Règle
// ─────────────────────────────────────────────────────────────────────────────

class _FormRegle extends ConsumerStatefulWidget {
  const _FormRegle({this.regle});
  final SuggestionRegle? regle;

  @override
  ConsumerState<_FormRegle> createState() => _FormRegleState();
}

class _FormRegleState extends ConsumerState<_FormRegle> {
  final _formKey = GlobalKey<FormState>();
  bool _envoi = false;
  String? _erreur;

  late TextEditingController _libelleCtrl;
  late TextEditingController _commPctCtrl;
  late TextEditingController _commMontantCtrl;
  late TextEditingController _prioriteCtrl;
  bool _actif = true;

  String? _produitDeclId;
  String? _activiteDecId;
  String? _produitSuggId;

  @override
  void initState() {
    super.initState();
    final r = widget.regle;
    _libelleCtrl = TextEditingController(text: r?.libelle ?? '');
    _commPctCtrl = TextEditingController(
        text: r != null && r.commissionPercent > 0
            ? r.commissionPercent.toStringAsFixed(1)
            : '');
    _commMontantCtrl = TextEditingController(
        text: r != null && r.commissionMontantCfa > 0 ? '${r.commissionMontantCfa}' : '');
    _prioriteCtrl = TextEditingController(text: '${r?.priorite ?? 0}');
    _actif = r?.actif ?? true;
    _produitDeclId = r?.produitDeclencheurId;
    _activiteDecId = r?.activiteDeclencheurId;
    _produitSuggId = r?.produitSuggereId;
  }

  @override
  void dispose() {
    _libelleCtrl.dispose();
    _commPctCtrl.dispose();
    _commMontantCtrl.dispose();
    _prioriteCtrl.dispose();
    super.dispose();
  }

  Future<void> _enregistrer() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_produitSuggId == null) {
      setState(() => _erreur = 'Choisissez le produit à suggérer.');
      return;
    }
    if (_produitDeclId == null && _activiteDecId == null) {
      setState(() => _erreur = 'Choisissez au moins un déclencheur.');
      return;
    }
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      final fiche = FicheSuggestionRegle(
        id: widget.regle?.id,
        produitDeclencheurId: _produitDeclId,
        activiteDeclencheurId: _activiteDecId,
        produitSuggereId: _produitSuggId!,
        libelle: _libelleCtrl.text.trim(),
        commissionPercent: double.tryParse(_commPctCtrl.text.replaceAll(',', '.')) ?? 0,
        commissionMontantCfa: int.tryParse(_commMontantCtrl.text) ?? 0,
        priorite: int.tryParse(_prioriteCtrl.text) ?? 0,
        actif: _actif,
      );
      await ref.read(actionsManagerProvider).enregistrerSuggestionRegle(fiche);
      if (mounted) Navigator.pop(context);
    } on Failure catch (f) {
      if (mounted) setState(() => _erreur = f.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalogueEtat = ref.watch(catalogueProvider);
    final activites = catalogueEtat.valueOrNull ?? [];

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 16),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.regle == null ? 'Nouvelle règle' : 'Modifier la règle',
                  style: TextStyle(
                    color: Neon.texte,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 20),

                // ── Déclencheur ────────────────────────────────────────
                const _SectionLabel(
                  label: 'DÉCLENCHEUR',
                  sous: 'Produit OU catégorie qui déclenche la suggestion',
                ),
                const SizedBox(height: 8),
                _SelectorProduit(
                  activites: activites,
                  label: 'Produit déclencheur (optionnel)',
                  selectedId: _produitDeclId,
                  onChanged: (id) => setState(() => _produitDeclId = id),
                ),
                const SizedBox(height: 8),
                _SelectorActivite(
                  activites: activites,
                  label: 'Catégorie déclencheur (optionnel)',
                  selectedId: _activiteDecId,
                  onChanged: (id) => setState(() => _activiteDecId = id),
                ),

                const SizedBox(height: 20),

                // ── Produit suggéré ─────────────────────────────────────
                const _SectionLabel(label: 'ARTICLE SUGGÉRÉ'),
                const SizedBox(height: 8),
                _SelectorProduit(
                  activites: activites,
                  label: 'Article à proposer *',
                  selectedId: _produitSuggId,
                  onChanged: (id) => setState(() => _produitSuggId = id),
                  obligatoire: true,
                ),

                const SizedBox(height: 20),

                // ── Message & Commission ────────────────────────────────
                const _SectionLabel(label: 'COMMISSION & MESSAGE'),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _libelleCtrl,
                  style: TextStyle(color: Neon.texte),
                  decoration: _deco('Message court (ex: Souvent pris ensemble)'),
                  maxLength: 60,
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                      Text('$currentLength/$maxLength',
                          style: TextStyle(color: Neon.gris, fontSize: 11)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _commPctCtrl,
                        style: TextStyle(color: Neon.texte),
                        decoration: _deco('Commission %'),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _commMontantCtrl,
                        style: TextStyle(color: Neon.texte),
                        decoration: _deco('Commission fixe (FCFA)'),
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Text(
                    'Si les deux sont définis, le montant fixe prend la priorité.',
                    style: TextStyle(color: Neon.gris, fontSize: 11),
                  ),
                ),

                const SizedBox(height: 8),
                TextFormField(
                  controller: _prioriteCtrl,
                  style: TextStyle(color: Neon.texte),
                  decoration: _deco('Priorité (0 = normale, plus élevé = prioritaire)'),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                ),

                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Règle active',
                      style: TextStyle(color: Neon.texte, fontWeight: FontWeight.w600)),
                  value: _actif,
                  activeThumbColor: Neon.emeraude,
                  onChanged: (v) => setState(() => _actif = v),
                ),

                if (_erreur != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.error, color: Neon.crimson, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_erreur!,
                            style: const TextStyle(color: Neon.crimson, fontSize: 13)),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 20),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Neon.emeraude,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: _envoi ? null : _enregistrer,
                  icon: _envoi
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check),
                  label: Text(widget.regle == null ? 'Créer la règle' : 'Enregistrer'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Annuler'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static InputDecoration _deco(String label) => InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Neon.gris),
        filled: true,
        fillColor: Neon.carteHaute,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Neon.bordure),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Neon.bordure),
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Sélecteurs produit / activité
// ─────────────────────────────────────────────────────────────────────────────

class _SelectorProduit extends StatelessWidget {
  const _SelectorProduit({
    required this.activites,
    required this.label,
    required this.selectedId,
    required this.onChanged,
    this.obligatoire = false,
  });

  final List<ActiviteCatalogue> activites;
  final String label;
  final String? selectedId;
  final ValueChanged<String?> onChanged;
  final bool obligatoire;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Neon.gris, fontSize: 13),
        filled: true,
        fillColor: Neon.carteHaute,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Neon.bordure),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Neon.bordure),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: selectedId,
          isExpanded: true,
          dropdownColor: Neon.carte,
          style: TextStyle(color: Neon.texte, fontSize: 14),
          hint: Text(
            obligatoire ? 'Sélectionner *' : 'Aucun (optionnel)',
            style: TextStyle(color: Neon.gris, fontSize: 13),
          ),
          items: [
            if (!obligatoire)
              DropdownMenuItem<String?>(
                value: null,
                child: Text('Aucun', style: TextStyle(color: Neon.gris)),
              ),
            for (final act in activites)
              for (final art in act.articles)
                DropdownMenuItem<String?>(
                  value: art.id,
                  child: Text(
                    '${act.icone} ${art.nom}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
          onChanged: onChanged,
          selectedItemBuilder: (_) => [
            if (!obligatoire)
              Text('Aucun', style: TextStyle(color: Neon.gris)),
            for (final act in activites)
              for (final art in act.articles)
                Text(art.nom, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class _SelectorActivite extends StatelessWidget {
  const _SelectorActivite({
    required this.activites,
    required this.label,
    required this.selectedId,
    required this.onChanged,
  });

  final List<ActiviteCatalogue> activites;
  final String label;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Neon.gris, fontSize: 13),
        filled: true,
        fillColor: Neon.carteHaute,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Neon.bordure),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Neon.bordure),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: selectedId,
          isExpanded: true,
          dropdownColor: Neon.carte,
          style: TextStyle(color: Neon.texte, fontSize: 14),
          hint: Text('Aucune (optionnel)',
              style: TextStyle(color: Neon.gris, fontSize: 13)),
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Text('Aucune', style: TextStyle(color: Neon.gris)),
            ),
            for (final act in activites)
              DropdownMenuItem<String?>(
                value: act.id,
                child: Text('${act.icone} ${act.nom}'),
              ),
          ],
          onChanged: onChanged,
          selectedItemBuilder: (_) => [
            Text('Aucune', style: TextStyle(color: Neon.gris)),
            for (final act in activites) Text(act.nom, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Onglet 2 : Performances
// ─────────────────────────────────────────────────────────────────────────────

class _OngletPerformances extends ConsumerWidget {
  const _OngletPerformances();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(statsSuggestionsProvider);
    return etat.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => _Erreur(message: '$e', onRetry: () => ref.invalidate(statsSuggestionsProvider)),
      data: (stats) => _PanneauStats(stats: stats),
    );
  }
}

class _PanneauStats extends StatelessWidget {
  const _PanneauStats({required this.stats});
  final StatsSuggestions stats;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // ── Résumé 30 jours ────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Neon.carteHaute,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Neon.bordure),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Neon.emeraude.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text('30 derniers jours',
                        style: TextStyle(
                            color: Neon.emeraude,
                            fontSize: 11,
                            fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _StatCell(
                      label: 'Ventes via suggestion',
                      valeur: '${stats.nbSuggestions}',
                      icone: Icons.psychology_outlined,
                    ),
                  ),
                  Expanded(
                    child: _StatCell(
                      label: 'CA généré',
                      valeur: Fcfa.formater(stats.totalVentesCfa),
                      icone: Icons.trending_up,
                      couleur: Neon.emeraude,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _StatCell(
                      label: 'Commissions dues',
                      valeur: Fcfa.formater(stats.totalCommissionsCfa),
                      icone: Icons.star_outline,
                      couleur: Neon.ambre,
                    ),
                  ),
                  Expanded(
                    child: _StatCell(
                      label: 'Commissions créditées',
                      valeur: Fcfa.formater(stats.commissionsCrediteesCfa),
                      icone: Icons.check_circle_outline,
                      couleur: Neon.emeraude,
                    ),
                  ),
                ],
              ),
              if (stats.nbAffiches > 0) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _StatCell(
                        label: 'Popups affichés',
                        valeur: '${stats.nbAffiches}',
                        icone: Icons.fullscreen_rounded,
                        couleur: Neon.gris,
                      ),
                    ),
                    Expanded(
                      child: _StatCell(
                        label: 'Taux de conversion',
                        valeur: '${stats.tauxConversionPercent} %',
                        icone: Icons.insights_rounded,
                        couleur: stats.tauxConversionPercent >= 20
                            ? Neon.emeraude
                            : Neon.ambre,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 20),

        // ── Top performers ────────────────────────────────────────────
        if (stats.topPerformers.isEmpty)
          const _Vide(
            icone: Icons.emoji_events_outlined,
            texte: 'Aucune vente par suggestion',
            sousTexte: 'Les données apparaîtront ici\naprès les premières suggestions vendues.',
          )
        else ...[
          Text(
            'TOP VENDEURS DE SUGGESTIONS',
            style: TextStyle(
              color: Neon.gris,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < stats.topPerformers.length; i++)
            _LignePerf(rang: i + 1, perf: stats.topPerformers[i]),
        ],
      ],
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.label,
    required this.valeur,
    required this.icone,
    this.couleur,
  });

  final String label;
  final String valeur;
  final IconData icone;
  final Color? couleur;
  Color get _coul => couleur ?? Neon.texte;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icone, size: 14, color: _coul),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label,
                  style: TextStyle(color: Neon.gris, fontSize: 11),
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          valeur,
          style: TextStyle(
            color: _coul,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _LignePerf extends StatelessWidget {
  const _LignePerf({required this.rang, required this.perf});
  final int rang;
  final PerformanceSuggestion perf;

  @override
  Widget build(BuildContext context) {
    final Color medaille = switch (rang) {
      1 => const Color(0xFFFFD700),
      2 => const Color(0xFFC0C0C0),
      3 => const Color(0xFFCD7F32),
      _ => Neon.gris,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Neon.bordure),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: medaille.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text('$rang',
                  style: TextStyle(
                      color: medaille, fontSize: 13, fontWeight: FontWeight.w800)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(perf.employeNom,
                    style: TextStyle(
                        color: Neon.texte, fontSize: 13, fontWeight: FontWeight.w700)),
                Text(
                  '${perf.nbVentes} vente${perf.nbVentes > 1 ? 's' : ''} · ${Fcfa.formater(perf.ventesCfa)}',
                  style: TextStyle(color: Neon.gris, fontSize: 12),
                ),
              ],
            ),
          ),
          if (perf.commissionsCfa > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Neon.emeraude.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '+ ${Fcfa.formater(perf.commissionsCfa)}',
                style: const TextStyle(
                    color: Neon.emeraude, fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Helpers
// ─────────────────────────────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, this.sous});
  final String label;
  final String? sous;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                color: Neon.gris, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
        if (sous != null)
          Text(sous!, style: TextStyle(color: Neon.gris, fontSize: 11)),
      ],
    );
  }
}

class _Erreur extends StatelessWidget {
  const _Erreur({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Neon.crimson, size: 48),
            const SizedBox(height: 12),
            Text(message,
                style: TextStyle(color: Neon.gris),
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Vide extends StatelessWidget {
  const _Vide({
    required this.icone,
    required this.texte,
    required this.sousTexte,
  });
  final IconData icone;
  final String texte;
  final String sousTexte;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 56, color: Neon.gris),
            const SizedBox(height: 16),
            Text(texte,
                style: TextStyle(
                    color: Neon.gris, fontSize: 15, fontWeight: FontWeight.w500),
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(sousTexte,
                style: TextStyle(color: Neon.gris, fontSize: 13),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

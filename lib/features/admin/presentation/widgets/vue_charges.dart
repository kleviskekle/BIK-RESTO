import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/dates.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../domain/entities/admin_entities.dart';
import '../controllers/admin_providers.dart';

/// Charges : à payer puis payées (60 derniers jours), saisie et reconduction.
class VueCharges extends ConsumerWidget {
  const VueCharges({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final charges = ref.watch(chargesProvider);
    final etablissements = ref.watch(etablissementsProvider).valueOrNull ?? const <Etablissement>[];
    final filtre = ref.watch(filtreEtablissementProvider);

    void nouvelle() {
      if (etablissements.isEmpty) return;
      showDialog<void>(
        context: context,
        builder: (_) => DialogueCharge(
          charge: Charge(
            restaurantId: filtre ?? etablissements.first.id,
            categorie: CategorieCharge.loyer,
            libelle: '',
            montant: 0,
          ),
          etablissements: etablissements,
        ),
      );
    }

    Future<void> reconduire() async {
      var nb = 0;
      final messager = ScaffoldMessenger.of(context);
      final ok = await executerAction(
        context,
        ref,
        () async => nb = await ref.read(actionsAdminProvider).reconduireCharges(filtre),
      );
      if (ok) {
        messager
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(nb == 0
                ? 'Rien à reconduire : aucun loyer ni salaire le mois précédent, ou déjà reconduits.'
                : '$nb charge(s) reconduite(s) au prochain 5 du mois.'),
          ));
      }
    }

    return RefreshIndicator(
      onRefresh: () => ref.refresh(chargesProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: etablissements.isEmpty ? null : nouvelle,
                icon: const Icon(Icons.add),
                label: const Text('Nouvelle charge'),
              ),
              OutlinedButton.icon(
                onPressed: reconduire,
                icon: const Icon(Icons.event_repeat),
                label: const Text('Reconduire loyers et salaires'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...charges.when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            loading: () => const [Center(child: CircularProgressIndicator())],
            error: (e, _) => [Text('$e')],
            data: (liste) {
              final aPayer = liste.where((c) => !c.estPaye).toList();
              final payees = liste.where((c) => c.estPaye).toList();
              final total = aPayer.fold<int>(0, (s, c) => s + c.montant);
              return [
                Text('À payer · ${Fcfa.formater(total)}', style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                if (aPayer.isEmpty) const Text('Aucune charge à payer.'),
                for (final c in aPayer) _LigneCharge(c, etablissements: etablissements),
                const SizedBox(height: 16),
                Text('Payées (60 derniers jours)', style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                if (payees.isEmpty) const Text('Aucune.'),
                for (final c in payees) _LigneCharge(c, etablissements: etablissements),
              ];
            },
          ),
        ],
      ),
    );
  }
}

class _LigneCharge extends ConsumerWidget {
  const _LigneCharge(this.c, {required this.etablissements});

  final Charge c;
  final List<Etablissement> etablissements;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final retard = c.enRetard(DateTime.now());

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => DialogueCharge(charge: c, etablissements: etablissements),
        ),
        leading: Icon(
          c.estPaye ? Icons.check_circle : (retard ? Icons.warning_amber : Icons.schedule),
          color: c.estPaye ? Colors.green.shade700 : (retard ? theme.colorScheme.error : null),
        ),
        title: Text(c.libelle),
        subtitle: Text([
          c.categorie.libelle,
          if (c.dateEcheance != null)
            '${retard ? 'en retard · ' : ''}échéance ${Dates.jourMois(c.dateEcheance!)}',
          if (c.activite != null) c.activite!,
          if (c.restaurant != null) c.restaurant!,
        ].join(' · ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(Fcfa.formater(c.montant), style: const TextStyle(fontWeight: FontWeight.w700)),
            if (!c.estPaye)
              IconButton(
                tooltip: 'Marquer comme payée',
                icon: const Icon(Icons.task_alt),
                onPressed: () => executerAction(
                  context,
                  ref,
                  () => ref.read(actionsAdminProvider).payerCharge(c),
                  messageSucces: '« ${c.libelle} » payée',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class DialogueCharge extends ConsumerStatefulWidget {
  const DialogueCharge({super.key, required this.charge, required this.etablissements});

  final Charge charge;
  final List<Etablissement> etablissements;

  @override
  ConsumerState<DialogueCharge> createState() => _DialogueChargeState();
}

class _DialogueChargeState extends ConsumerState<DialogueCharge> {
  late String _restaurantId = widget.charge.restaurantId;
  late String? _activiteId = widget.charge.activiteId;
  late CategorieCharge _categorie = widget.charge.categorie;
  late final _libelle = TextEditingController(text: widget.charge.libelle);
  late final _montant =
      TextEditingController(text: widget.charge.montant > 0 ? '${widget.charge.montant}' : '');
  late DateTime? _echeance = widget.charge.dateEcheance;
  late bool _payee = widget.charge.estPaye;
  bool _envoi = false;

  bool get _nouvelle => widget.charge.id == null;
  int? get _montantSaisi => int.tryParse(_montant.text);
  bool get _valide => _libelle.text.trim().length >= 2 && (_montantSaisi ?? 0) > 0;

  List<ActiviteRef> get _activites =>
      widget.etablissements.where((e) => e.id == _restaurantId).firstOrNull?.activites ?? const [];

  @override
  void dispose() {
    _libelle.dispose();
    _montant.dispose();
    super.dispose();
  }

  Future<void> _choisirDate() async {
    final maintenant = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _echeance ?? maintenant,
      firstDate: DateTime(maintenant.year - 1),
      lastDate: DateTime(maintenant.year + 2),
    );
    if (d != null) setState(() => _echeance = d);
  }

  Future<void> _enregistrer() async {
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsAdminProvider).enregistrerCharge(Charge(
            id: widget.charge.id,
            restaurantId: _restaurantId,
            activiteId: _activiteId,
            categorie: _categorie,
            libelle: _libelle.text.trim(),
            montant: _montantSaisi!,
            dateEcheance: _echeance,
            estPaye: _payee,
          )),
      messageSucces: _nouvelle ? 'Charge ajoutée' : 'Charge enregistrée',
    );
    if (!mounted) return;
    setState(() => _envoi = false);
    if (ok) Navigator.pop(context);
  }

  Future<void> _supprimer() async {
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsAdminProvider).supprimerCharge(widget.charge),
      messageSucces: 'Charge supprimée',
    );
    if (!mounted) return;
    setState(() => _envoi = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_nouvelle ? 'Nouvelle charge' : 'Modifier la charge'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.etablissements.length > 1) ...[
                DropdownButtonFormField<String>(
                  initialValue: _restaurantId,
                  decoration: const InputDecoration(labelText: 'Établissement', border: OutlineInputBorder()),
                  items: [
                    for (final e in widget.etablissements) DropdownMenuItem(value: e.id, child: Text(e.nom)),
                  ],
                  onChanged: (v) => setState(() {
                    _restaurantId = v ?? _restaurantId;
                    _activiteId = null;
                  }),
                ),
                const SizedBox(height: 12),
              ],
              DropdownButtonFormField<CategorieCharge>(
                initialValue: _categorie,
                decoration: const InputDecoration(labelText: 'Catégorie', border: OutlineInputBorder()),
                items: [
                  for (final c in CategorieCharge.values) DropdownMenuItem(value: c, child: Text(c.libelle)),
                ],
                onChanged: (v) => setState(() => _categorie = v ?? _categorie),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _libelle,
                autofocus: _nouvelle,
                maxLength: 255,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Libellé (ex. Loyer octobre, Salaire Awa)',
                  border: OutlineInputBorder(),
                ),
              ),
              TextField(
                controller: _montant,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Montant',
                  suffixText: 'FCFA',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _activites.any((a) => a.id == _activiteId) ? _activiteId : null,
                decoration: const InputDecoration(
                  labelText: 'Activité concernée',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Commune (non affectée)')),
                  for (final a in _activites) DropdownMenuItem<String?>(value: a.id, child: Text(a.nom)),
                ],
                onChanged: (v) => setState(() => _activiteId = v),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(_echeance == null ? 'Sans échéance' : 'Échéance : ${Dates.complet(_echeance!)}'),
                trailing: TextButton(onPressed: _choisirDate, child: const Text('Choisir')),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Déjà payée'),
                value: _payee,
                onChanged: (v) => setState(() => _payee = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (!_nouvelle)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: _envoi ? null : _supprimer,
            child: const Text('Supprimer'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: _valide && !_envoi ? _enregistrer : null,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

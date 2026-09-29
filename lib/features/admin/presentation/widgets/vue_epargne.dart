import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/dates.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../domain/entities/admin_entities.dart';
import '../controllers/admin_providers.dart';
import 'barres_jours.dart';

/// Plan d'épargne calculé jusqu'au prochain 5 du mois + historique.
class VueEpargne extends ConsumerStatefulWidget {
  const VueEpargne({super.key});

  @override
  ConsumerState<VueEpargne> createState() => _VueEpargneState();
}

class _VueEpargneState extends ConsumerState<VueEpargne> {
  double? _tauxGlisse; // valeur affichée pendant le glissement

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final taux = ref.watch(tauxEpargneProvider);
    final plan = ref.watch(planEpargneProvider);
    final etablissements = ref.watch(etablissementsProvider).valueOrNull ?? const <Etablissement>[];

    return RefreshIndicator(
      onRefresh: () => ref.refresh(planEpargneProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ...plan.when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            loading: () => const [Center(child: CircularProgressIndicator())],
            error: (e, _) => [Text('$e')],
            data: (p) => [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  TuileChiffre(
                    titre: 'Épargne conseillée',
                    valeur: Fcfa.formater(p.epargneConseillee),
                    detail: Text('d’ici le ${Dates.jourMois(p.echeance)}', style: theme.textTheme.bodySmall),
                    principal: true,
                  ),
                  TuileChiffre(
                    titre: 'Par semaine',
                    valeur: Fcfa.formater(p.versementHebdo),
                    detail: Text('${p.semaines} versement(s)', style: theme.textTheme.bodySmall),
                  ),
                  TuileChiffre(
                    titre: 'Épargné ce mois',
                    valeur: Fcfa.formater(p.epargneMois),
                    detail:
                        Text('total : ${Fcfa.formater(p.epargneTotale)}', style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Calcul jusqu’au ${Dates.jourMois(p.echeance)} (${p.jours} jours)',
                          style: theme.textTheme.titleMedium),
                      const SizedBox(height: 8),
                      _Ligne('Ventes prévues', p.ventesPrevues, signe: '+'),
                      _Ligne('Charges à payer', p.chargesAPayer, signe: '−'),
                      _Ligne('Achats de stock estimés', p.achatsStockEstimes, signe: '−'),
                      _Ligne('Réserve de sécurité (10 %)', p.reserveSecurite, signe: '−'),
                      const Divider(),
                      _Ligne('Capacité d’épargne', p.capacite, fort: true),
                      const SizedBox(height: 12),
                      if (p.deficit)
                        Row(
                          children: [
                            Icon(Icons.error, color: theme.colorScheme.error),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Déficit prévu de ${Fcfa.formater(-p.capacite)} : pas d’épargne conseillée '
                                'avant l’échéance. Réduisez les charges ou reportez des achats.',
                                style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      Text('Part de la capacité à épargner : ${(_tauxGlisse ?? taux.toDouble()).round()} %'),
                      Slider(
                        value: _tauxGlisse ?? taux.toDouble(),
                        min: 0,
                        max: 100,
                        divisions: 20,
                        label: '${(_tauxGlisse ?? taux.toDouble()).round()} %',
                        onChanged: (v) => setState(() => _tauxGlisse = v),
                        onChangeEnd: (v) {
                          ref.read(tauxEpargneProvider.notifier).state = v.round();
                          setState(() => _tauxGlisse = null);
                        },
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: etablissements.isEmpty
                              ? null
                              : () => showDialog<void>(
                                    context: context,
                                    builder: (_) => _DialogueVersement(
                                      etablissements: etablissements,
                                      montantConseille: p.versementHebdo,
                                    ),
                                  ),
                          icon: const Icon(Icons.savings_outlined),
                          label: const Text('Enregistrer un versement'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Derniers versements', style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              if (p.historique.isEmpty) const Text('Aucun versement enregistré.'),
              for (final v in p.historique)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.savings_outlined),
                  title: Text(Fcfa.formater(v.montant)),
                  subtitle:
                      Text([Dates.complet(v.date), if (v.motif != null) v.motif!, v.restaurant].join(' · ')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Ligne extends StatelessWidget {
  const _Ligne(this.libelle, this.montant, {this.signe, this.fort = false});

  final String libelle;
  final int montant;
  final String? signe;
  final bool fort;

  @override
  Widget build(BuildContext context) {
    final style = fort ? const TextStyle(fontWeight: FontWeight.w700) : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 18, child: Text(signe ?? '=', style: style)),
          Expanded(child: Text(libelle, style: style)),
          Text(Fcfa.formater(montant), style: style),
        ],
      ),
    );
  }
}

class _DialogueVersement extends ConsumerStatefulWidget {
  const _DialogueVersement({required this.etablissements, required this.montantConseille});

  final List<Etablissement> etablissements;
  final int montantConseille;

  @override
  ConsumerState<_DialogueVersement> createState() => _DialogueVersementState();
}

class _DialogueVersementState extends ConsumerState<_DialogueVersement> {
  late String _restaurantId = ref.read(filtreEtablissementProvider) ?? widget.etablissements.first.id;
  late final _montant =
      TextEditingController(text: widget.montantConseille > 0 ? '${widget.montantConseille}' : '');
  final _motif = TextEditingController();
  bool _envoi = false;

  int? get _montantSaisi => int.tryParse(_montant.text);

  @override
  void dispose() {
    _montant.dispose();
    _motif.dispose();
    super.dispose();
  }

  Future<void> _valider() async {
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsAdminProvider).enregistrerEpargne(
          _restaurantId, _montantSaisi!, _motif.text.trim().isEmpty ? null : _motif.text.trim()),
      messageSucces: 'Versement de ${Fcfa.formater(_montantSaisi!)} enregistré',
    );
    if (!mounted) return;
    setState(() => _envoi = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Versement d’épargne'),
      content: SizedBox(
        width: 400,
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
                onChanged: (v) => setState(() => _restaurantId = v ?? _restaurantId),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _montant,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Montant versé',
                suffixText: 'FCFA',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _motif,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'Motif (facultatif, ex. Épargne semaine 40)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: (_montantSaisi ?? 0) > 0 && !_envoi ? _valider : null,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

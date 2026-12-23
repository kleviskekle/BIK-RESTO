import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/errors/failures.dart';
import '../domain/mise_en_place.dart';
import 'alerte_mise_en_place.dart';
import 'mise_en_place_providers.dart';
import 'suivi_mise_en_place.dart';

const _messageBase =
    'La mise en place shawarma sera disponible après la mise à jour de la base (migration 094).';

final _heure = DateFormat('HH:mm');

// ═════════════════════════════════════════════════════════════════════════════
// Section « Mise en place » (gérant et admin) : ce qui se passe maintenant,
// les lots du jour, les réglages du calcul et les plats concernés.
// ═════════════════════════════════════════════════════════════════════════════

class VueMiseEnPlace extends ConsumerWidget {
  const VueMiseEnPlace({super.key, this.restaurantId});

  /// null = établissement de l'utilisateur connecté.
  final String? restaurantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(configMiseEnPlaceProvider(restaurantId));
    return RefreshIndicator(
      onRefresh: () => ref.refresh(configMiseEnPlaceProvider(restaurantId).future),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: config.when(
          loading: () =>
              const [Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))],
          error: (e, _) => [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(baseMiseEnPlaceAbsente(e) ? _messageBase : '$e', textAlign: TextAlign.center),
            ),
            if (!baseMiseEnPlaceAbsente(e))
              TextButton(
                onPressed: () => ref.invalidate(configMiseEnPlaceProvider(restaurantId)),
                child: const Text('Réessayer'),
              ),
          ],
          data: (c) => [
            if (c.preparations.isEmpty)
              _CarteCreer(produits: c.produits, restaurantId: restaurantId)
            else
              for (final p in c.preparations) ...[
                _CarteMaintenant(preparation: p),
                const SizedBox(height: 12),
                _EditeurPreparation(
                  key: ValueKey('mep-${p.id}'),
                  initiale: p,
                  produits: c.produits,
                  restaurantId: restaurantId,
                ),
                const SizedBox(height: 20),
              ],
          ],
        ),
      ),
    );
  }
}

void _messageErreur(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(e is Failure ? e.message : '$e'),
    backgroundColor: Theme.of(context).colorScheme.error,
  ));
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte, {this.sousTitre, this.action});

  final String texte;
  final String? sousTitre;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(texte, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                if (sousTitre != null) Text(sousTitre!, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// Ce que voit la cuisine maintenant, et les lots du jour.
class _CarteMaintenant extends StatelessWidget {
  const _CarteMaintenant({required this.preparation});

  final PreparationConfig preparation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = preparation.etat;
    final nom = preparation.nom;
    final lignes = <String>[
      if (e != null) ...[
        if (e.lot != null)
          'Lot de ${e.lot!.lanceLe == null ? '' : _heure.format(e.lot!.lanceLe!)} : '
              '${e.lot!.vendus} vendu${e.lot!.vendus > 1 ? 's' : ''} sur ${e.lot!.total}, '
              '${quantiteDe(nom, e.restants)} prêt${e.restants > 1 ? 's' : ''} à toaster.',
        if (e.aLancer) 'La cuisine voit : « ${e.titreAction} ».',
        if (e.doitRetirer) 'La cuisine voit : « ${e.titreAction} ».',
        if (!e.aLancer && !e.doitRetirer && !(e.lot != null && e.raison == RaisonMiseEnPlace.enCours))
          e.raison.explication,
        texteAttendus(e),
        if (e.enRetard) texteRetard(e),
        e.texteBilan,
        'D’habitude à cette heure : ${e.prevision.habituelACetteHeure.toStringAsFixed(1).replaceAll('.', ',')} '
            'vendus depuis ${preparation.heureDebut}.',
      ],
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Titre('Mise en place ${nom.toLowerCase()} : maintenant',
                sousTitre: preparation.actif ? null : 'Désactivée : la cuisine ne voit rien.'),
            for (final l in lignes)
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(l, style: theme.textTheme.bodyLarge)),
            const Divider(height: 24),
            Text('Lots du jour', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            if (preparation.lotsDuJour.isEmpty)
              Text('Aucun lot pour l’instant.', style: theme.textTheme.bodyMedium)
            else
              for (final l in preparation.lotsDuJour)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '${l.lanceLe == null ? '' : _heure.format(l.lanceLe!)} · ${l.quantite} préparé${l.quantite > 1 ? 's' : ''}'
                    '${l.report > 0 ? ' (+${l.report} repris)' : ''}'
                    '${l.propose != null && l.propose != l.quantite ? ' · ${l.propose} proposé${l.propose! > 1 ? 's' : ''}' : ''}'
                    '${l.retires > 0 ? ' · ${l.retires} retiré${l.retires > 1 ? 's' : ''}' : ''}'
                    '${l.lancePar == null ? '' : ' · ${l.lancePar}'}',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _CarteCreer extends ConsumerStatefulWidget {
  const _CarteCreer({required this.produits, this.restaurantId});

  final List<ProduitDisponible> produits;
  final String? restaurantId;

  @override
  ConsumerState<_CarteCreer> createState() => _CarteCreerState();
}

class _CarteCreerState extends ConsumerState<_CarteCreer> {
  bool _envoi = false;

  Future<void> _creer() async {
    setState(() => _envoi = true);
    final exclus = RegExp(r'poulet|kfc|shawarma 2', caseSensitive: false);
    final produits = [
      for (final p in widget.produits)
        if (p.poste == 'cuisine' && p.nom.toLowerCase().contains('shawarma') && !exclus.hasMatch(p.nom))
          ProduitMiseEnPlace(produitId: p.id, nom: p.nom),
    ];
    try {
      await ref
          .read(miseEnPlaceRepositoryProvider)
          .enregistrer(PreparationConfig(produits: produits), restaurantId: widget.restaurantId);
      ref.invalidate(configMiseEnPlaceProvider(widget.restaurantId));
    } on Failure catch (e) {
      if (mounted) _messageErreur(context, e);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Titre('Mise en place shawarma',
                  sousTitre: 'La cuisine prépare d’avance un petit lot, calé sur les ventes : '
                      'à la commande, il ne reste qu’à toaster.'),
              FilledButton.icon(
                onPressed: _envoi ? null : _creer,
                icon: const Icon(Icons.add),
                label: const Text('Activer la mise en place shawarma'),
              ),
            ],
          ),
        ),
      );
}

/// Réglages du calcul et plats concernés, enregistrés d'un coup.
class _EditeurPreparation extends ConsumerStatefulWidget {
  const _EditeurPreparation({super.key, required this.initiale, required this.produits, this.restaurantId});

  final PreparationConfig initiale;
  final List<ProduitDisponible> produits;
  final String? restaurantId;

  @override
  ConsumerState<_EditeurPreparation> createState() => _EditeurPreparationState();
}

class _EditeurPreparationState extends ConsumerState<_EditeurPreparation> {
  late PreparationConfig _p = widget.initiale;
  bool _envoi = false;

  bool get _modifie => _p != widget.initiale;

  Future<void> _enregistrer() async {
    setState(() => _envoi = true);
    try {
      await ref.read(miseEnPlaceRepositoryProvider).enregistrer(_p, restaurantId: widget.restaurantId);
      ref.invalidate(configMiseEnPlaceProvider(widget.restaurantId));
      ref.invalidate(etatMiseEnPlaceProvider(widget.restaurantId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Réglages enregistrés')));
      }
    } on Failure catch (e) {
      if (mounted) _messageErreur(context, e);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  Future<void> _choisirHeure(String actuelle, void Function(String) onChange) async {
    final morceaux = actuelle.split(':');
    final choix = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.tryParse(morceaux.first) ?? 12, minute: int.tryParse(morceaux.last) ?? 0),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (choix != null) {
      onChange('${choix.hour.toString().padLeft(2, '0')}:${choix.minute.toString().padLeft(2, '0')}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nom = _p.nom.toLowerCase();
    final choisis = {for (final x in _p.produits) x.produitId: x};
    final cuisine = widget.produits.where((x) => x.poste != 'aucun').toList()
      ..sort((a, b) {
        final pa = choisis.containsKey(a.id) ? 0 : (a.nom.toLowerCase().contains(nom) ? 1 : 2);
        final pb = choisis.containsKey(b.id) ? 0 : (b.nom.toLowerCase().contains(nom) ? 1 : 2);
        return pa != pb ? pa.compareTo(pb) : a.nom.compareTo(b.nom);
      });

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Titre(
              'Réglages',
              sousTitre: 'Le lot proposé suit les ventes des mêmes jours de la semaine et des 14 derniers jours, '
                  'ajustées au rythme du jour.',
              action: Switch(
                key: const ValueKey('mep-actif'),
                value: _p.actif,
                onChanged: (v) => setState(() => _p = _p.copie(actif: v)),
              ),
            ),
            _Reglage(
              cle: 'horizon',
              titre: 'Préparer pour les prochaines',
              aide: 'Le lot couvre les ventes attendues sur cette durée.',
              valeur: _p.horizonMin,
              unite: 'min',
              min: 15,
              max: 120,
              pas: 15,
              onChange: (v) => setState(() => _p = _p.copie(horizonMin: v)),
            ),
            _Reglage(
              cle: 'conservation',
              titre: 'Garder un $nom préparé au plus',
              aide: 'Au-delà, la cuisine est invitée à le retirer.',
              valeur: _p.conservationMin,
              unite: 'min',
              min: 30,
              max: 240,
              pas: 15,
              onChange: (v) => setState(() => _p = _p.copie(conservationMin: v)),
            ),
            _Reglage(
              cle: 'part',
              titre: 'Part des ventes prévues à préparer',
              aide: 'Moins de 100 % : moins de pertes, un peu plus de commandes faites à la minute.',
              valeur: _p.partPct,
              unite: '%',
              min: 40,
              max: 150,
              pas: 10,
              onChange: (v) => setState(() => _p = _p.copie(partPct: v)),
            ),
            _Reglage(
              cle: 'lot-min',
              titre: 'Lot le plus petit',
              valeur: _p.lotMin,
              min: 1,
              max: _p.lotMax,
              onChange: (v) => setState(() => _p = _p.copie(lotMin: v)),
            ),
            _Reglage(
              cle: 'lot-max',
              titre: 'Lot le plus grand',
              valeur: _p.lotMax,
              min: _p.lotMin,
              max: 30,
              onChange: (v) => setState(() => _p = _p.copie(lotMax: v)),
            ),
            _Reglage(
              cle: 'relance',
              titre: 'Proposer le lot suivant quand il en reste',
              valeur: _p.relance,
              min: 0,
              max: 10,
              onChange: (v) => setState(() => _p = _p.copie(relance: v)),
            ),
            _Reglage(
              cle: 'creux',
              titre: 'Heure calme : pas de lot sous',
              aide: 'Si moins de ventes sont attendues, la cuisine prépare à la commande.',
              valeur: _p.seuilCreux,
              unite: 'attendus',
              min: 1,
              max: 10,
              onChange: (v) => setState(() => _p = _p.copie(seuilCreux: v)),
            ),
            _Reglage(
              cle: 'rappel',
              titre: 'Rappeler le gérant et l’admin si un lot attend',
              aide: 'Lot proposé à la cuisine et pas encore lancé.',
              valeur: _p.rappelMin,
              unite: 'min',
              min: 5,
              max: 60,
              pas: 5,
              onChange: (v) => setState(() => _p = _p.copie(rappelMin: v)),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Propositions de'),
              trailing: Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    key: const ValueKey('mep-heure-debut'),
                    onPressed: () => _choisirHeure(_p.heureDebut, (h) => setState(() => _p = _p.copie(heureDebut: h))),
                    child: Text(_p.heureDebut),
                  ),
                  const Text('à'),
                  OutlinedButton(
                    key: const ValueKey('mep-heure-fin'),
                    onPressed: () => _choisirHeure(
                        _p.derniereProposition, (h) => setState(() => _p = _p.copie(derniereProposition: h))),
                    child: Text(_p.derniereProposition),
                  ),
                ],
              ),
            ),
            const Divider(height: 24),
            Text('Plats qui consomment un $nom préparé',
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            Text('Chaque vente de ces plats fait baisser le nombre prêt à toaster.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            for (final produit in cuisine)
              CheckboxListTile(
                key: ValueKey('mep-produit-${produit.id}'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: choisis.containsKey(produit.id),
                title: Text(produit.nom),
                subtitle: Text(produit.activite),
                secondary: choisis.containsKey(produit.id)
                    ? DropdownButton<double>(
                        value: choisis[produit.id]!.portions,
                        items: [
                          for (final v in <double>{1, 2, 3, 4, choisis[produit.id]!.portions})
                            DropdownMenuItem(value: v, child: Text('× ${v % 1 == 0 ? v.toInt() : v}')),
                        ],
                        onChanged: (v) => setState(() => _p = _p.copie(produits: [
                              for (final x in _p.produits)
                                if (x.produitId == produit.id) x.avecPortions(v ?? 1) else x,
                            ])),
                      )
                    : null,
                onChanged: (v) => setState(() => _p = _p.copie(produits: [
                      for (final x in _p.produits)
                        if (x.produitId != produit.id) x,
                      if (v == true) ProduitMiseEnPlace(produitId: produit.id, nom: produit.nom),
                    ])),
              ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey('mep-enregistrer'),
                onPressed: !_modifie || _envoi ? null : _enregistrer,
                icon: const Icon(Icons.save),
                label: const Text('Enregistrer'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Reglage extends StatelessWidget {
  const _Reglage({
    required this.cle,
    required this.titre,
    this.aide,
    required this.valeur,
    this.unite,
    required this.min,
    required this.max,
    this.pas = 1,
    required this.onChange,
  });

  final String cle;
  final String titre;
  final String? aide;
  final int valeur;
  final String? unite;
  final int min;
  final int max;
  final int pas;
  final void Function(int) onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(titre, style: theme.textTheme.bodyLarge)),
              IconButton(
                key: ValueKey('mep-$cle-moins'),
                visualDensity: VisualDensity.compact,
                onPressed: valeur - pas >= min ? () => onChange(valeur - pas) : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 40),
                child: Text(
                  unite == null ? '$valeur' : '$valeur $unite',
                  key: ValueKey('mep-$cle-valeur'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                key: ValueKey('mep-$cle-plus'),
                visualDensity: VisualDensity.compact,
                onPressed: valeur + pas <= max ? () => onChange(valeur + pas) : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          if (aide != null) Text(aide!, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

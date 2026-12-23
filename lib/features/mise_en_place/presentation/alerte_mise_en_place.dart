import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/errors/failures.dart';
import '../../../core/notifications/alerte_systeme.dart';
import '../../../core/notifications/alertes_sonores.dart';
import '../domain/mise_en_place.dart';
import 'mise_en_place_providers.dart';

final _heure = DateFormat('HH:mm');

const _vert = Color(0xFF16A34A);
const _orange = Color(0xFFF59E0B);
const _rouge = Color(0xFFDC2626);

/// Durée du « Plus tard » de la cuisine.
const reportMiseEnPlace = Duration(minutes: 10);

/// « Environ 5 attendus dans les 45 prochaines minutes (journée plus forte que d'habitude) ».
String texteAttendus(EtatPreparation p) {
  final n = p.prevision.attendus.round();
  final base = 'Environ $n attendu${n > 1 ? 's' : ''} dans les ${p.horizonMin} prochaines minutes';
  final r = p.prevision.texteRythme;
  return r == null ? base : '$base ($r)';
}

// ═════════════════════════════════════════════════════════════════════════════
// Cuisine : plein écran qui sonne quand il faut lancer un lot (« Démarrez
// 4 shawarmas ») ou retirer des shawarmas préparés depuis trop longtemps.
// Gros chiffres lisibles de loin, un seul gros bouton pour confirmer.
// ═════════════════════════════════════════════════════════════════════════════

class AlerteMiseEnPlace extends ConsumerStatefulWidget {
  const AlerteMiseEnPlace({super.key, required this.preparation, this.restaurantId});

  final EtatPreparation preparation;
  final String? restaurantId;

  @override
  ConsumerState<AlerteMiseEnPlace> createState() => _AlerteMiseEnPlaceState();
}

class _AlerteMiseEnPlaceState extends ConsumerState<AlerteMiseEnPlace> {
  late final AlertesSonores _sons;
  late final AlerteSysteme _systeme;
  late int _quantite;
  bool _envoi = false;
  String? _erreur;

  EtatPreparation get _p => widget.preparation;

  @override
  void initState() {
    super.initState();
    _quantite = _p.propositionQuantite ?? 1;
    _sons = ref.read(alertesSonoresProvider);
    _systeme = ref.read(alerteSystemeProvider);
    _sons.demarrerAlerteContinue(this, SonAlerte.clocheCuisine);
    _sons.notifier(titre: '🌯 ${_p.titreAction}', corps: 'BIK Resto — Cuisine');
  }

  @override
  void dispose() {
    _sons.arreterAlerte(this);
    _systeme.finAlerte();
    super.dispose();
  }

  void _reporter() {
    _sons.arreterAlerte(this);
    ref.read(reportMiseEnPlaceJusquaProvider.notifier).state = DateTime.now().add(reportMiseEnPlace);
  }

  Future<void> _confirmer() async {
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    final ctrl = ref.read(etatMiseEnPlaceProvider(widget.restaurantId).notifier);
    try {
      if (_p.doitRetirer) {
        await ctrl.retirer(_p.id, _p.aRetirer);
      } else {
        await ctrl.lancer(_p.id, _quantite);
      }
      ref.read(reportMiseEnPlaceJusquaProvider.notifier).state = null;
    } on Failure catch (f) {
      if (mounted) setState(() => _erreur = f.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final retrait = _p.doitRetirer;
    final etroit = MediaQuery.sizeOf(context).width < 520;
    final theme = Theme.of(context);
    final nom = _p.nom.toLowerCase();

    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            BandeauCuisine(
              couleur: retrait ? _rouge : _orange,
              icone: retrait ? Icons.delete_sweep : Icons.local_fire_department,
              titre: retrait ? 'Mise en place : trop anciens' : 'Mise en place $nom',
              sousTitre: retrait
                  ? 'Préparés depuis plus de ${_p.conservationMin} min.'
                  : 'Préparez d’avance : à la commande, il ne restera qu’à toaster.',
              action: TextButton.icon(
                key: const ValueKey('mep-reporter'),
                style: TextButton.styleFrom(foregroundColor: retrait ? Colors.white : Colors.black),
                onPressed: _envoi ? null : _reporter,
                icon: const Icon(Icons.snooze),
                label: Text('Plus tard (${reportMiseEnPlace.inMinutes} min)'),
              ),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        retrait ? 'À RETIRER' : 'DÉMARREZ',
                        style: TextStyle(
                          fontSize: etroit ? 26 : 34,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 3,
                          color: retrait ? _rouge : _orange,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (retrait)
                        _GrosChiffre(valeur: _p.aRetirer)
                      else
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _BoutonRond(
                              cle: 'mep-moins',
                              icone: Icons.remove,
                              onPressed: _quantite > 1 && !_envoi ? () => setState(() => _quantite--) : null,
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              child: _GrosChiffre(valeur: _quantite),
                            ),
                            _BoutonRond(
                              cle: 'mep-plus',
                              icone: Icons.add,
                              onPressed: _quantite < 50 && !_envoi ? () => setState(() => _quantite++) : null,
                            ),
                          ],
                        ),
                      Text(
                        quantiteDe(_p.nom, retrait ? _p.aRetirer : _quantite).replaceFirst(RegExp(r'^\d+ '), ''),
                        style: TextStyle(fontSize: etroit ? 28 : 36, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 18),
                      if (retrait) ...[
                        _Ligne(
                          icone: Icons.schedule,
                          texte: 'Le plus ancien attend depuis ${_p.lot?.agePlusAncienMin ?? 0} min.',
                        ),
                        const _Ligne(
                          icone: Icons.info_outline,
                          texte: 'Jetez-les, puis confirmez. Un nouveau lot sera proposé si les ventes le demandent.',
                        ),
                      ] else ...[
                        _Ligne(icone: Icons.trending_up, texte: texteAttendus(_p)),
                        if (_p.restants > 0)
                          _Ligne(
                            icone: Icons.inventory_2_outlined,
                            texte: 'Déjà prêt${_p.restants > 1 ? 's' : ''} : ${quantiteDe(_p.nom, _p.restants)}, '
                                'gardé${_p.restants > 1 ? 's' : ''} dans ce lot.',
                          ),
                        _Ligne(
                          icone: Icons.timer_outlined,
                          texte: 'À servir dans les ${_p.conservationMin} min. Le décompte suit les commandes.',
                        ),
                      ],
                      if (_erreur != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(_erreur!, style: TextStyle(color: theme.colorScheme.error)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: etroit ? 64 : 76,
                child: FilledButton.icon(
                  key: const ValueKey('mep-confirmer'),
                  style: FilledButton.styleFrom(
                    backgroundColor: retrait ? _rouge : _vert,
                    foregroundColor: Colors.white,
                    textStyle: theme.textTheme.titleLarge?.copyWith(fontSize: etroit ? 20 : 24, fontWeight: FontWeight.w900),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: _envoi ? null : _confirmer,
                  icon: _envoi
                      ? const SizedBox(
                          width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))
                      : Icon(retrait ? Icons.check : Icons.play_arrow, size: 32),
                  label: Text(retrait ? 'Retirés (${_p.aRetirer})' : 'C’est parti : je prépare $_quantite'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GrosChiffre extends StatelessWidget {
  const _GrosChiffre({required this.valeur});

  final int valeur;

  @override
  Widget build(BuildContext context) {
    final etroit = MediaQuery.sizeOf(context).width < 520;
    return Text(
      '$valeur',
      key: const ValueKey('mep-quantite'),
      style: TextStyle(fontSize: etroit ? 110 : 150, height: 1, fontWeight: FontWeight.w900),
    );
  }
}

class _BoutonRond extends StatelessWidget {
  const _BoutonRond({required this.cle, required this.icone, this.onPressed});

  final String cle;
  final IconData icone;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
        key: ValueKey(cle),
        iconSize: 40,
        padding: const EdgeInsets.all(14),
        onPressed: onPressed,
        icon: Icon(icone),
      );
}

class _Ligne extends StatelessWidget {
  const _Ligne({required this.icone, required this.texte});

  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icone, size: 22, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(child: Text(texte, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
            ],
          ),
        ),
      );
}

/// Bande de couleur en haut des écrans cuisine, lisible de loin.
class BandeauCuisine extends StatelessWidget {
  const BandeauCuisine({
    super.key,
    required this.couleur,
    required this.icone,
    required this.titre,
    this.sousTitre,
    this.action,
  });

  final Color couleur;
  final IconData icone;
  final String titre;
  final String? sousTitre;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final texte = couleur == _orange ? Colors.black : Colors.white;
    final etroit = MediaQuery.sizeOf(context).width < 520;
    return Container(
      width: double.infinity,
      color: couleur,
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          Icon(icone, size: etroit ? 30 : 40, color: texte),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titre, style: TextStyle(fontSize: etroit ? 19 : 24, fontWeight: FontWeight.w900, color: texte)),
                if (sousTitre != null && !etroit)
                  Text(sousTitre!, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: texte)),
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// « 0 vendu sur 4 du lot », « 3 vendus sur 4 du lot ».
String texteDecompte(LotMiseEnPlace lot) =>
    '${lot.vendus} vendu${lot.vendus > 1 ? 's' : ''} sur ${lot.total} du lot';

// ═════════════════════════════════════════════════════════════════════════════
// Bandeau sur l'écran de travail : « Shawarma : 3 prêts à toaster ».
// Un appui ouvre les actions (lancer un lot maintenant, corriger, retirer).
// ═════════════════════════════════════════════════════════════════════════════

class BandeauMiseEnPlace extends ConsumerWidget {
  const BandeauMiseEnPlace({super.key, required this.preparation, this.restaurantId});

  final EtatPreparation preparation;
  final String? restaurantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = preparation;
    final theme = Theme.of(context);
    final lot = p.lot;
    final couleur = p.doitRetirer
        ? _rouge
        : p.restants > 0
            ? _vert
            : theme.colorScheme.outline;
    final titre = p.doitRetirer
        ? '${p.nom} : ${quantiteDe(p.nom, p.aRetirer)} à retirer'
        : p.restants > 0
            ? '${p.nom} : ${p.restants} prêt${p.restants > 1 ? 's' : ''} à toaster'
            : '${p.nom} : aucun d’avance';
    // Décompte du lot validé par la cuisine : « 1 vendu sur 4 du lot ».
    final decompte = lot == null ? null : texteDecompte(lot);
    final details = <String>[
      if (lot != null && lot.lanceLe != null) 'lancé à ${_heure.format(lot.lanceLe!)}',
      if (lot == null || p.restants == 0) p.raison.explication,
    ];

    return Material(
      key: const ValueKey('bandeau-mise-en-place'),
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (_) => FeuilleMiseEnPlace(preparationId: p.id, restaurantId: restaurantId),
        ),
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: couleur, width: 2),
            color: couleur.withValues(alpha: 0.10),
          ),
          child: Row(
            children: [
              Icon(Icons.kebab_dining, size: 34, color: couleur == theme.colorScheme.outline ? theme.colorScheme.onSurfaceVariant : couleur),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titre, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                    if (decompte != null)
                      Text(decompte,
                          key: const ValueKey('mep-decompte'),
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: couleur == theme.colorScheme.outline ? null : couleur)),
                    if (details.isNotEmpty) Text(details.join(' · '), style: theme.textTheme.bodyMedium),
                    if (lot != null && lot.total > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (p.restants / lot.total).clamp(0.0, 1.0),
                            minHeight: 8,
                            color: couleur,
                            backgroundColor: theme.colorScheme.surfaceContainerHighest,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// Actions à la main : lancer un lot maintenant, corriger le nombre préparé,
/// retirer des shawarmas jetés.
class FeuilleMiseEnPlace extends ConsumerStatefulWidget {
  const FeuilleMiseEnPlace({super.key, required this.preparationId, this.restaurantId});

  final String preparationId;
  final String? restaurantId;

  @override
  ConsumerState<FeuilleMiseEnPlace> createState() => _FeuilleMiseEnPlaceState();
}

class _FeuilleMiseEnPlaceState extends ConsumerState<FeuilleMiseEnPlace> {
  int? _lancer;
  int? _corriger;
  int _retirer = 1;
  bool _envoi = false;
  String? _erreur;

  Future<void> _action(Future<void> Function(EtatMiseEnPlaceController c) f) async {
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      await f(ref.read(etatMiseEnPlaceProvider(widget.restaurantId).notifier));
      if (mounted) Navigator.pop(context);
    } on Failure catch (e) {
      if (mounted) setState(() => _erreur = e.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final etat = ref.watch(etatMiseEnPlaceProvider(widget.restaurantId)).valueOrNull;
    final p = etat?.preparations.where((x) => x.id == widget.preparationId).firstOrNull;
    if (p == null) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
    final theme = Theme.of(context);
    final lancer = _lancer ?? p.propositionQuantite ?? (p.cible != null && p.cible! > 0 ? p.cible! : 3);
    final lot = p.lot;
    final corriger = _corriger ?? lot?.quantite ?? 0;
    final retirer = _retirer.clamp(1, p.restants < 1 ? 1 : p.restants);

    Widget compteur(String cle, int v, int min, int max, void Function(int) onChange) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton.outlined(
              key: ValueKey('$cle-moins'),
              onPressed: v > min && !_envoi ? () => onChange(v - 1) : null,
              icon: const Icon(Icons.remove),
            ),
            SizedBox(
              width: 48,
              child: Text('$v',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
            ),
            IconButton.outlined(
              key: ValueKey('$cle-plus'),
              onPressed: v < max && !_envoi ? () => onChange(v + 1) : null,
              icon: const Icon(Icons.add),
            ),
          ],
        );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mise en place ${p.nom.toLowerCase()}', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              [
                texteAttendus(p),
                'Aujourd’hui : ${p.prevision.vendusAujourdhui} vendus, '
                    '${p.lotsDuJour} lot${p.lotsDuJour > 1 ? 's' : ''} préparé${p.lotsDuJour > 1 ? 's' : ''}'
                    '${p.retiresDuJour > 0 ? ', ${p.retiresDuJour} retiré${p.retiresDuJour > 1 ? 's' : ''}' : ''}.',
              ].join('\n'),
              style: theme.textTheme.bodyMedium,
            ),
            if (lot != null) ...[
              const Divider(height: 28),
              Text(
                'Lot de ${lot.lanceLe == null ? '' : _heure.format(lot.lanceLe!)}'
                '${lot.lancePar == null ? '' : ' (${lot.lancePar})'} : ${lot.quantite} préparé${lot.quantite > 1 ? 's' : ''}'
                '${lot.report > 0 ? ' + ${lot.report} repris' : ''}, ${lot.vendus} vendu${lot.vendus > 1 ? 's' : ''}'
                '${lot.retires > 0 ? ', ${lot.retires} retiré${lot.retires > 1 ? 's' : ''}' : ''}, '
                '${p.restants} restant${p.restants > 1 ? 's' : ''}.',
                style: theme.textTheme.bodyLarge,
              ),
            ],
            const Divider(height: 28),
            Row(
              children: [
                const Expanded(child: Text('Lancer un lot maintenant', style: TextStyle(fontWeight: FontWeight.w700))),
                compteur('mep-lancer', lancer, 1, 50, (v) => setState(() => _lancer = v)),
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey('mep-lancer-maintenant'),
                onPressed: _envoi ? null : () => _action((c) => c.lancer(p.id, lancer)),
                icon: const Icon(Icons.play_arrow),
                label: Text('Je prépare $lancer'),
              ),
            ),
            if (lot != null) ...[
              const Divider(height: 28),
              Row(
                children: [
                  const Expanded(
                    child: Text('Corriger le nombre préparé', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  compteur('mep-corriger', corriger, 0, 50, (v) => setState(() => _corriger = v)),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  key: const ValueKey('mep-corriger-valider'),
                  onPressed: _envoi || corriger == lot.quantite ? null : () => _action((c) => c.corriger(p.id, corriger)),
                  child: const Text('Corriger'),
                ),
              ),
            ],
            if (p.restants > 0) ...[
              const Divider(height: 28),
              Row(
                children: [
                  const Expanded(child: Text('Retirer (jetés)', style: TextStyle(fontWeight: FontWeight.w700))),
                  compteur('mep-retirer', retirer, 1, p.restants, (v) => setState(() => _retirer = v)),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  key: const ValueKey('mep-retirer-valider'),
                  style: OutlinedButton.styleFrom(foregroundColor: _rouge),
                  onPressed: _envoi ? null : () => _action((c) => c.retirer(p.id, retirer)),
                  child: Text('Retirer $retirer'),
                ),
              ),
            ],
            if (_erreur != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_erreur!, style: TextStyle(color: theme.colorScheme.error)),
              ),
          ],
        ),
      ),
    );
  }
}

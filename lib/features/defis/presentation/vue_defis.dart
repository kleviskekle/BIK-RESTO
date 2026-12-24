import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/failures.dart';
import '../domain/defi.dart';
import 'annonces_defis.dart';
import 'chemin_defis.dart' show CouleursDefis, TexteAvecPrix;
import 'defis_providers.dart';

const _messageBase = 'Les défis seront disponibles après la mise à jour de la base (migration 092).';

// ═════════════════════════════════════════════════════════════════════════════
// Section « Défis » (gérant et admin) : lancer des défis à bonus et suivre
// l'avancement de chaque serveuse.
// ═════════════════════════════════════════════════════════════════════════════

class VueDefis extends ConsumerWidget {
  const VueDefis({super.key, this.restaurantId});

  /// null = établissement de l'utilisateur connecté.
  final String? restaurantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final donnees = ref.watch(defisEquipeProvider(restaurantId));
    final jourChoisi = ref.watch(jourDefisEquipeProvider);
    final aujourdhui = DateUtils.dateOnly(DateTime.now());
    final jour = jourChoisi ?? aujourdhui;
    final estAujourdhui = DateUtils.isSameDay(jour, aujourdhui);

    return RefreshIndicator(
      onRefresh: () => ref.read(defisEquipeProvider(restaurantId).notifier).rafraichir(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: donnees.valueOrNull == null || jour.isBefore(aujourdhui)
                ? null
                : () => ouvrirNouveauDefi(context, ref, donnees.value!, restaurantId: restaurantId, jour: jour),
            icon: const Icon(Icons.add),
            label: const Text('Nouveau défi'),
          ),
          ...switch (donnees.valueOrNull?.quotidiens) {
            final quotidiens? when quotidiens.isNotEmpty => [
                const SizedBox(height: 16),
                Text('Chaque jour, jusqu\'à la pause',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                for (final q in quotidiens)
                  _CarteQuotidien(quotidien: q, donnees: donnees.value!, restaurantId: restaurantId),
                const Divider(height: 24),
              ],
            _ => const [SizedBox(height: 8)],
          },
          Row(
            children: [
              IconButton(
                tooltip: 'Jour précédent',
                onPressed: () =>
                    ref.read(jourDefisEquipeProvider.notifier).state = jour.subtract(const Duration(days: 1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  estAujourdhui ? 'Aujourd\'hui' : MaterialLocalizations.of(context).formatMediumDate(jour),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Jour suivant',
                onPressed: () => ref.read(jourDefisEquipeProvider.notifier).state = jour.add(const Duration(days: 1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...donnees.when(
            loading: () => const [Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))],
            error: (e, _) => [
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(baseDefisAbsente(e) ? _messageBase : (e is Failure ? e.message : '$e'),
                    textAlign: TextAlign.center),
              ),
              if (!baseDefisAbsente(e))
                TextButton(
                  onPressed: () => ref.invalidate(defisEquipeProvider(restaurantId)),
                  child: const Text('Réessayer'),
                ),
            ],
            data: (d) => [
              if (d.defis.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    d.quotidiens.isNotEmpty
                        ? 'Aucun défi ce jour-là.'
                        : 'Aucun défi ce jour-là.\nExemple : 10 shawarmas entre 19 h et 20 h pour 1 000 F, '
                            'chaque jour. Les serveuses le voient tout de suite sur leur écran de commande.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              for (final defi in d.defis)
                _CarteDefi(defi: defi, donnees: d, restaurantId: restaurantId),
            ],
          ),
        ],
      ),
    );
  }
}

class _CarteDefi extends ConsumerWidget {
  const _CarteDefi({required this.defi, required this.donnees, required this.restaurantId});

  final DefiEquipe defi;
  final DefisEquipeJour donnees;
  final String? restaurantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = defi.defi;
    final maintenant = donnees.maintenant();
    final couleurs = Theme.of(context).colorScheme;
    final (statut, couleurStatut) = !d.actif
        ? ('Arrêté', couleurs.outline)
        : maintenant.isBefore(d.debut)
            ? ('À venir', couleurs.outline)
            : maintenant.isBefore(d.fin)
                ? ('En cours', CouleursDefis.enCoursFonce)
                : ('Terminé', couleurs.outline);
    final cible = defi.utilisateurId == null
        ? 'Toutes les serveuses'
        : donnees.serveuses.where((s) => s.id == defi.utilisateurId).firstOrNull?.nom ??
            defi.serveuses.firstOrNull?.nom ??
            'Une serveuse';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${d.quantite} × ${d.nomProduits}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      TexteAvecPrix(
                        '${d.chaqueJour ? 'Chaque jour · ' : ''}${heure(d.debut)}–${heure(d.fin)} · bonus ${montantCourt(d.bonusCfa)} · ${d.mode.libelle} · $cible',
                        style: TextStyle(fontSize: 13, color: couleurs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Chip(
                  label: Text(statut),
                  labelStyle: TextStyle(color: couleurStatut, fontWeight: FontWeight.w700),
                  side: BorderSide(color: couleurStatut),
                  visualDensity: VisualDensity.compact,
                ),
                PopupMenuButton<String>(
                  tooltip: 'Actions',
                  onSelected: (choix) async {
                    if (choix == 'refaire') {
                      await ouvrirNouveauDefi(context, ref, donnees,
                          restaurantId: restaurantId, jour: DateUtils.dateOnly(DateTime.now()), modele: defi);
                    } else if (choix == 'arreter') {
                      await _arreter(context, ref);
                    } else if (choix == 'pause') {
                      await mettreEnPauseQuotidien(context, ref, d.quotidienId!, restaurantId: restaurantId);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'refaire', child: Text('Refaire ce défi')),
                    if (d.chaqueJour && donnees.quotidiens.any((q) => q.id == d.quotidienId && !q.enPause))
                      const PopupMenuItem(value: 'pause', child: Text('Mettre en pause (chaque jour)'))
                    else if (d.actif && maintenant.isBefore(d.fin))
                      const PopupMenuItem(value: 'arreter', child: Text('Arrêter le défi')),
                  ],
                ),
              ],
            ),
            if (d.paliers.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 8),
                child: TexteAvecPrix(
                  'Gains : ${d.tousPaliers.map((p) => '${montantCourt(p.bonusCfa)} à ${p.seuil}').join(' · ')}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: couleurs.onSurfaceVariant),
                ),
              ),
            if (d.produits.length > 1 || d.titre.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 8),
                child: Text('Produits : ${d.produits.map((p) => p.nom).join(', ')}',
                    style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant)),
              ),
            const SizedBox(height: 10),
            if (defi.serveuses.isEmpty)
              Text('Aucune serveuse active.', style: TextStyle(color: couleurs.onSurfaceVariant)),
            for (final s in defi.serveuses)
              Padding(
                padding: const EdgeInsets.only(bottom: 6, right: 8),
                child: Row(
                  children: [
                    SizedBox(width: 96, child: Text(s.nom, overflow: TextOverflow.ellipsis)),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: d.quantite == 0 ? 0 : (s.vendus / d.quantite).clamp(0, 1).toDouble(),
                          minHeight: 10,
                          color: s.gagne ? CouleursDefis.reussi : CouleursDefis.enCours,
                          backgroundColor: couleurs.surfaceContainerHighest,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 92,
                      child: Text(
                        s.gagne
                            ? 'Gagné ✓'
                            : s.bonusCfa > 0
                                ? '${s.vendus}/${d.quantite} · +${montantCourt(s.bonusCfa)}'
                                : '${s.vendus}/${d.quantite}',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: s.bonusCfa > 0 && !s.gagne ? 12 : null,
                          color: s.gagne || s.bonusCfa > 0 ? CouleursDefis.reussiFonce : couleurs.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (defi.bonusVersesCfa > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Bonus gagnés : ${montantCourt(defi.bonusVersesCfa)} (dans le pourboire, payés avec la paie)',
                  style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _arreter(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Arrêter ce défi ?'),
        content: const Text(
            'Les ventes ne compteront plus. Les bonus déjà gagnés restent acquis. Un défi pas encore commencé est supprimé.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Arrêter')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(defisEquipeProvider(restaurantId).notifier).arreter(defi.defi.id);
    } catch (e) {
      if (context.mounted) _erreur(context, e);
    }
  }
}

/// Défi permanent : se répète chaque jour jusqu'à la pause.
class _CarteQuotidien extends ConsumerWidget {
  const _CarteQuotidien({required this.quotidien, required this.donnees, required this.restaurantId});

  final DefiQuotidien quotidien;
  final DefisEquipeJour donnees;
  final String? restaurantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = quotidien;
    final couleurs = Theme.of(context).colorScheme;
    final cible = q.utilisateurId == null ? 'Toutes les serveuses' : (q.serveuse ?? 'Une serveuse');
    final couleurStatut = q.enPause ? couleurs.outline : CouleursDefis.reussiFonce;
    final paliers = [...q.paliers.map((p) => '${montantCourt(p.bonusCfa)} à ${p.seuil}'), '${montantCourt(q.bonusCfa)} à ${q.quantite}'];

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: q.enPause ? couleurs.surfaceContainerLow : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${q.quantite} × ${q.nomProduits}',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: q.enPause ? couleurs.onSurfaceVariant : null)),
                      const SizedBox(height: 2),
                      TexteAvecPrix(
                        'Chaque jour ${q.heureDebut}–${q.heureFin}${q.traverseMinuit ? ' (le lendemain)' : ''} · '
                        'bonus ${montantCourt(q.bonusCfa)} · ${q.mode.libelle} · $cible',
                        style: TextStyle(fontSize: 13, color: couleurs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Chip(
                  avatar: Icon(q.enPause ? Icons.pause : Icons.repeat, size: 16, color: couleurStatut),
                  label: Text(q.enPause ? 'En pause' : 'Actif'),
                  labelStyle: TextStyle(color: couleurStatut, fontWeight: FontWeight.w700),
                  side: BorderSide(color: couleurStatut),
                  visualDensity: VisualDensity.compact,
                ),
                PopupMenuButton<String>(
                  tooltip: 'Actions',
                  onSelected: (choix) async {
                    if (choix == 'refaire') {
                      await ouvrirNouveauDefi(context, ref, donnees,
                          restaurantId: restaurantId,
                          jour: DateUtils.dateOnly(DateTime.now()),
                          modele: q.commeModele(DateUtils.dateOnly(DateTime.now())));
                    } else if (choix == 'supprimer') {
                      await _supprimer(context, ref);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'refaire', child: Text('Copier ce défi')),
                    PopupMenuItem(value: 'supprimer', child: Text('Supprimer')),
                  ],
                ),
              ],
            ),
            if (q.paliers.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 8),
                child: TexteAvecPrix('Gains : ${paliers.join(' · ')}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: couleurs.onSurfaceVariant)),
              ),
            if (q.produits.length > 1 || q.titre.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 8),
                child: Text('Produits : ${q.produits.map((p) => p.nom).join(', ')}',
                    style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant)),
              ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    q.bonusVersesCfa > 0
                        ? 'Bonus gagnés depuis le début : ${montantCourt(q.bonusVersesCfa)}'
                        : q.enPause
                            ? 'Ne revient plus jusqu\'à la reprise.'
                            : 'Revient tout seul chaque jour.',
                    style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant),
                  ),
                ),
                if (q.enPause)
                  FilledButton.tonalIcon(
                    onPressed: () => _reprendre(context, ref),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Reprendre'),
                  )
                else
                  TextButton.icon(
                    onPressed: () => mettreEnPauseQuotidien(context, ref, q.id, restaurantId: restaurantId),
                    icon: const Icon(Icons.pause),
                    label: const Text('Mettre en pause'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _reprendre(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(defisEquipeProvider(restaurantId).notifier).gererQuotidien(quotidien.id, 'reprendre');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Défi repris : il revient chaque jour.')),
        );
      }
    } catch (e) {
      if (context.mounted) _erreur(context, e);
    }
  }

  Future<void> _supprimer(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer ce défi ?'),
        content: const Text('Il ne reviendra plus. Les bonus déjà gagnés restent acquis.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(defisEquipeProvider(restaurantId).notifier).gererQuotidien(quotidien.id, 'supprimer');
    } catch (e) {
      if (context.mounted) _erreur(context, e);
    }
  }
}

/// Met un défi permanent en pause, après confirmation.
Future<void> mettreEnPauseQuotidien(BuildContext context, WidgetRef ref, String quotidienId,
    {required String? restaurantId}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Mettre ce défi en pause ?'),
      content: const Text('Il ne reviendra plus chaque jour jusqu\'à ce que vous le repreniez. '
          'Le défi d\'aujourd\'hui s\'arrête ; les bonus déjà gagnés restent acquis.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mettre en pause')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await ref.read(defisEquipeProvider(restaurantId).notifier).gererQuotidien(quotidienId, 'pause');
  } catch (e) {
    if (context.mounted) _erreur(context, e);
  }
}

void _erreur(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(e is Failure ? e.message : '$e'),
    backgroundColor: Theme.of(context).colorScheme.error,
  ));
}

// ─────────────────────────────────────────────────────────────────────────────
// Création
// ─────────────────────────────────────────────────────────────────────────────

Future<void> ouvrirNouveauDefi(
  BuildContext context,
  WidgetRef ref,
  DefisEquipeJour donnees, {
  required String? restaurantId,
  required DateTime jour,
  DefiEquipe? modele,
}) async {
  final nouveau = await showModalBottomSheet<NouveauDefi>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => FormulaireDefi(donnees: donnees, jour: jour, modele: modele),
  );
  if (nouveau == null || !context.mounted) return;
  try {
    await ref.read(defisEquipeProvider(restaurantId).notifier).creer(nouveau);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(messageDefiLance(nouveau, DateTime.now()))),
      );
    }
  } catch (e) {
    if (context.mounted) _erreur(context, e);
  }
}

/// Confirmation après création. Un défi permanent dont le créneau du jour
/// est déjà passé commence le lendemain.
String messageDefiLance(NouveauDefi d, DateTime maintenant) {
  if (!d.chaqueJour) return 'Défi lancé : les serveuses le voient sur leur écran.';
  final aujourdhui = DateUtils.dateOnly(maintenant);
  final hhmm = '${maintenant.hour.toString().padLeft(2, '0')}:${maintenant.minute.toString().padLeft(2, '0')}';
  final traverse = d.heureFin.compareTo(d.heureDebut) <= 0;
  final passe = !DateUtils.dateOnly(d.jour).isAfter(aujourdhui) && !traverse && d.heureFin.compareTo(hhmm) <= 0;
  return passe
      ? 'Défi lancé : il commence demain à ${d.heureDebut}, puis chaque jour jusqu\'à la pause.'
      : 'Défi lancé : il revient chaque jour jusqu\'à la pause.';
}

class FormulaireDefi extends StatefulWidget {
  const FormulaireDefi({super.key, required this.donnees, required this.jour, this.modele});

  final DefisEquipeJour donnees;
  final DateTime jour;
  final DefiEquipe? modele;

  @override
  State<FormulaireDefi> createState() => _FormulaireDefiState();
}

class _FormulaireDefiState extends State<FormulaireDefi> {
  final _recherche = TextEditingController();
  final _titre = TextEditingController();
  late final _bonus = TextEditingController(text: '${widget.modele?.defi.bonusCfa ?? 1000}');
  late final Set<String> _produits = {...?widget.modele?.defi.produits.map((p) => p.id)};
  late int _quantite = widget.modele?.defi.quantite ?? 10;
  late TimeOfDay _debut;
  late TimeOfDay _fin;
  late ModeDefi _mode = widget.modele?.defi.mode ?? ModeDefi.chacune;
  late String? _serveuse = widget.modele?.utilisateurId;

  /// Par défaut, un défi revient chaque jour jusqu'à la pause (demande du 24 déc.).
  bool _chaqueJour = true;
  String? _message;

  /// Paliers intermédiaires saisis : (quantité, bonus).
  late final List<(TextEditingController, TextEditingController)> _paliers = [
    for (final p in widget.modele?.defi.paliers ?? const <PalierDefi>[])
      (TextEditingController(text: '${p.seuil}'), TextEditingController(text: '${p.bonusCfa}')),
  ];

  static int _arrondi50(num v) => ((v / 50).round() * 50).clamp(0, 100000).toInt();

  /// Active les paliers avec des valeurs proposées (30 % et 60 % de l'objectif).
  void _activerPaliers(bool actif) {
    setState(() {
      for (final (q, b) in _paliers) {
        q.dispose();
        b.dispose();
      }
      _paliers.clear();
      if (!actif) return;
      final bonus = int.tryParse(_bonus.text.replaceAll(RegExp(r'\s'), '')) ?? 1000;
      final seuils = <int>{
        for (final f in const [0.3, 0.6])
          if ((_quantite * f).round() >= 1 && (_quantite * f).round() < _quantite) (_quantite * f).round(),
      };
      var i = 0;
      for (final q in seuils) {
        final b = _arrondi50(bonus * (i == 0 ? 0.2 : 0.3));
        _paliers.add((TextEditingController(text: '$q'), TextEditingController(text: '$b')));
        i++;
      }
      if (_paliers.isEmpty) _message = 'Il faut un objectif d\'au moins 2 pour des paliers.';
    });
  }

  @override
  void initState() {
    super.initState();
    final m = widget.modele?.defi;
    if (m != null) {
      _debut = TimeOfDay.fromDateTime(m.debut);
      _fin = TimeOfDay.fromDateTime(m.fin);
    } else {
      final maintenant = TimeOfDay.now();
      final estAujourdhui = DateUtils.isSameDay(widget.jour, DateTime.now());
      _debut = estAujourdhui ? maintenant : const TimeOfDay(hour: 19, minute: 0);
      _fin = TimeOfDay(hour: (_debut.hour + 1) % 24, minute: _debut.minute);
    }
    _titre.text = widget.modele?.defi.titre ?? '';
  }

  @override
  void dispose() {
    for (final (q, b) in _paliers) {
      q.dispose();
      b.dispose();
    }
    _recherche.dispose();
    _titre.dispose();
    _bonus.dispose();
    super.dispose();
  }

  String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _choisirHeure(bool debut) async {
    final t = await showTimePicker(
      context: context,
      initialTime: debut ? _debut : _fin,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t != null) setState(() => debut ? _debut = t : _fin = t);
  }

  void _valider() {
    final bonus = int.tryParse(_bonus.text.replaceAll(RegExp(r'\s'), ''));
    if (_produits.isEmpty) return setState(() => _message = 'Choisissez au moins un produit.');
    if (bonus == null || bonus < 0 || bonus > 100000) {
      return setState(() => _message = 'Bonus entre 0 et 100 000 F.');
    }
    if (_hhmm(_debut) == _hhmm(_fin)) return setState(() => _message = 'Le début et la fin sont identiques.');
    final paliers = <PalierDefi>[];
    for (final (q, b) in _paliers) {
      final seuil = int.tryParse(q.text.trim());
      final gain = int.tryParse(b.text.replaceAll(RegExp(r'\s'), ''));
      if (seuil == null || seuil < 1 || seuil >= _quantite) {
        return setState(() => _message = 'Chaque palier doit être entre 1 et ${_quantite - 1} ventes.');
      }
      if (gain == null || gain < 0 || gain > 100000) {
        return setState(() => _message = 'Gain de palier entre 0 et 100 000 F.');
      }
      if (paliers.any((p) => p.seuil == seuil)) {
        return setState(() => _message = 'Deux paliers ont la même quantité.');
      }
      paliers.add(PalierDefi(seuil: seuil, bonusCfa: gain));
    }
    paliers.sort((a, b) => a.seuil.compareTo(b.seuil));
    Navigator.pop(
      context,
      NouveauDefi(
        produitIds: _produits.toList(),
        quantite: _quantite,
        jour: widget.jour,
        heureDebut: _hhmm(_debut),
        heureFin: _hhmm(_fin),
        bonusCfa: bonus,
        mode: _mode,
        utilisateurId: _serveuse,
        titre: _titre.text,
        paliers: paliers,
        chaqueJour: _chaqueJour,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final filtre = _recherche.text.trim().toLowerCase();
    final produits = widget.donnees.produits;
    final visibles = [
      for (final p in produits)
        if (_produits.contains(p.id) || filtre.isEmpty || p.nom.toLowerCase().contains(filtre)) p,
    ]..sort((a, b) => (_produits.contains(b.id) ? 1 : 0) - (_produits.contains(a.id) ? 1 : 0));
    final traverseMinuit = _fin.hour * 60 + _fin.minute <= _debut.hour * 60 + _debut.minute;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.85,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  children: [
                    Text('Nouveau défi', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    Text('Produits qui comptent', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _recherche,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Chercher : shawarma, awoyo…',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 170,
                      child: ListView(
                        children: [
                          for (final p in visibles.take(60))
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              value: _produits.contains(p.id),
                              onChanged: (v) => setState(() => v == true ? _produits.add(p.id) : _produits.remove(p.id)),
                              title: Text(p.nom),
                              subtitle: Text('${p.activite} · ${montantCourt(p.prix)}'),
                            ),
                        ],
                      ),
                    ),
                    if (filtre.isNotEmpty && visibles.where((p) => !_produits.contains(p.id)).length > 1)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => setState(() => _produits.addAll(visibles.map((p) => p.id))),
                          child: Text('Tout cocher « ${_recherche.text.trim()} »'),
                        ),
                      ),
                    const Divider(height: 24),
                    Row(
                      children: [
                        const Expanded(child: Text('Objectif (quantité)')),
                        IconButton.filledTonal(
                          onPressed: _quantite > 1 ? () => setState(() => _quantite--) : null,
                          icon: const Icon(Icons.remove),
                        ),
                        SizedBox(
                          width: 48,
                          child: Text('$_quantite',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                        ),
                        IconButton.filledTonal(
                          onPressed: _quantite < 1000 ? () => setState(() => _quantite++) : null,
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _choisirHeure(true),
                            icon: const Icon(Icons.schedule),
                            label: Text('De ${_hhmm(_debut)}'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _choisirHeure(false),
                            icon: const Icon(Icons.flag_outlined),
                            label: Text('À ${_hhmm(_fin)}'),
                          ),
                        ),
                      ],
                    ),
                    if (traverseMinuit)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('Finit le lendemain à ${_hhmm(_fin)}.',
                            style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant)),
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _chaqueJour,
                      onChanged: (v) => setState(() => _chaqueJour = v),
                      secondary: Icon(Icons.repeat, color: _chaqueJour ? CouleursDefis.reussiFonce : null),
                      title: const Text('Répéter chaque jour'),
                      subtitle: Text(_chaqueJour
                          ? 'Revient tout seul tous les jours, jusqu\'à ce que vous le mettiez en pause'
                          : DateUtils.isSameDay(widget.jour, DateTime.now())
                              ? 'Seulement aujourd\'hui'
                              : 'Seulement le ${MaterialLocalizations.of(context).formatMediumDate(widget.jour)}'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _bonus,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Bonus (FCFA)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final m in const [500, 1000, 2000, 5000])
                          ActionChip(
                            label: Text(montantCourt(m)),
                            onPressed: () => setState(() => _bonus.text = '$m'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _paliers.isNotEmpty,
                      onChanged: _activerPaliers,
                      title: const Text('Gains par étapes (paliers)'),
                      subtitle: const Text('Petits gains en chemin, par exemple 200 F à 3 ventes'),
                    ),
                    for (var i = 0; i < _paliers.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            const Text('À '),
                            SizedBox(
                              width: 64,
                              child: TextField(
                                controller: _paliers[i].$1,
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.center,
                                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                              ),
                            ),
                            const Text(' ventes : '),
                            Expanded(
                              child: TextField(
                                controller: _paliers[i].$2,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                    isDense: true, border: OutlineInputBorder(), suffixText: 'F'),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Retirer ce palier',
                              onPressed: () => setState(() {
                                final (q, b) = _paliers.removeAt(i);
                                q.dispose();
                                b.dispose();
                              }),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                    if (_paliers.isNotEmpty && _paliers.length < 3)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => setState(() => _paliers.add((TextEditingController(), TextEditingController()))),
                          icon: const Icon(Icons.add),
                          label: const Text('Ajouter un palier'),
                        ),
                      ),
                    if (_paliers.isNotEmpty)
                      Text('Puis ${_bonus.text} F à $_quantite ventes (objectif du défi).',
                          style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant)),
                    const SizedBox(height: 12),
                    SegmentedButton<ModeDefi>(
                      segments: const [
                        ButtonSegment(value: ModeDefi.chacune, label: Text('Chacune peut gagner')),
                        ButtonSegment(value: ModeDefi.premiere, label: Text('La première gagne')),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (s) => setState(() => _mode = s.first),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      initialValue: _serveuse,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Pour', border: OutlineInputBorder(), isDense: true),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Toutes les serveuses')),
                        for (final s in widget.donnees.serveuses) DropdownMenuItem(value: s.id, child: Text(s.nom)),
                      ],
                      onChanged: (v) => setState(() => _serveuse = v),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _titre,
                      maxLength: 80,
                      decoration: const InputDecoration(
                        labelText: 'Nom affiché (facultatif)',
                        hintText: 'ex. Shawarmas du soir',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Text(_message!, style: TextStyle(color: couleurs.error, fontWeight: FontWeight.w600)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _valider,
                    icon: const Icon(Icons.rocket_launch_outlined),
                    label: Text(
                      _produits.isEmpty
                          ? 'Lancer le défi'
                          : '${_chaqueJour ? 'Chaque jour' : 'Lancer'} : $_quantite en ${_hhmm(_debut)}–${_hhmm(_fin)} = ${_bonus.text} F',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


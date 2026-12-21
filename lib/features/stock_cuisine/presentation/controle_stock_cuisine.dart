import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/errors/failures.dart';
import '../../../core/notifications/alerte_systeme.dart';
import '../../../core/notifications/alertes_sonores.dart';
import '../domain/stock_cuisine.dart';
import 'stock_cuisine_providers.dart';

final _heure = DateFormat('HH:mm');

/// Rappel repoussé par la cuisine (« Plus tard ») : pas de sonnerie avant.
final reportStockJusquaProvider = StateProvider<DateTime?>((ref) => null);

/// Résultat du dernier comptage, affiché en plein écran jusqu'à « Retour ».
final resultatStockProvider = StateProvider<EtatStockCuisine?>((ref) => null);

/// true si l'écran de comptage doit s'afficher en cuisine maintenant.
bool comptageAFaire(EtatStockCuisine? etat, DateTime? reportJusqua, DateTime maintenant) =>
    etat != null && etat.aControler && (reportJusqua == null || maintenant.isAfter(reportJusqua));

const _vert = Color(0xFF16A34A);
const _orange = Color(0xFFF59E0B);
const _rouge = Color(0xFFDC2626);
const _gris = Color(0xFF71717A);

Color couleurStatut(StatutStock s) => switch (s) {
      StatutStock.ok => _vert,
      StatutStock.juste => _orange,
      StatutStock.manque => _rouge,
      StatutStock.inconnu => _gris,
    };

IconData iconeStatut(StatutStock s) => switch (s) {
      StatutStock.ok => Icons.check_circle,
      StatutStock.juste => Icons.warning_amber_rounded,
      StatutStock.manque => Icons.error,
      StatutStock.inconnu => Icons.help_outline,
    };

StatutStock statutNiveau(NiveauStock n) => switch (n) {
      NiveauStock.tresSuffisant => StatutStock.ok,
      NiveauStock.suffisant => StatutStock.juste,
      NiveauStock.pasAssez => StatutStock.manque,
    };

IconData iconeNiveau(NiveauStock n) => switch (n) {
      NiveauStock.tresSuffisant => Icons.sentiment_very_satisfied,
      NiveauStock.suffisant => Icons.sentiment_neutral,
      NiveauStock.pasAssez => Icons.sentiment_very_dissatisfied,
    };

/// Mot affiché en gros sur une tuile : « Ça tient », « Juste », « Manque 2 »...
String motStatut(EtatIngredient i) {
  if (i.parNiveau) return i.niveau?.libelle ?? 'Pas vérifié';
  return switch (i.statut) {
    StatutStock.ok => 'Ça tient',
    StatutStock.juste => 'Juste',
    StatutStock.manque => 'Manque ${i.manque ?? ''}'.trim(),
    StatutStock.inconnu => 'Pas compté',
  };
}

// ═════════════════════════════════════════════════════════════════════════════
// Cuisine : plein écran qui sonne aux heures de contrôle (19:00, 20:00...) et
// selon les commandes. Conçu pour le rush : une tuile par ingrédient, gros
// chiffres ou trois gros boutons de couleur, un seul bouton pour valider.
// ═════════════════════════════════════════════════════════════════════════════

class ControleStockCuisine extends ConsumerStatefulWidget {
  const ControleStockCuisine({super.key, required this.etat});

  final EtatStockCuisine etat;

  @override
  ConsumerState<ControleStockCuisine> createState() => _ControleStockCuisineState();
}

class _ControleStockCuisineState extends ConsumerState<ControleStockCuisine> {
  late final AlertesSonores _sons;
  late final AlerteSysteme _systeme;

  @override
  void initState() {
    super.initState();
    _sons = ref.read(alertesSonoresProvider);
    _systeme = ref.read(alerteSystemeProvider);
    _sons.demarrerAlerteContinue(this, SonAlerte.clocheCuisine);
    _sons.notifier(titre: '📦 ${widget.etat.titreRappel}', corps: 'BIK Resto — Cuisine');
  }

  @override
  void dispose() {
    _sons.arreterAlerte(this);
    _systeme.finAlerte();
    super.dispose();
  }

  void _reporter() {
    _sons.arreterAlerte(this);
    ref.read(reportStockJusquaProvider.notifier).state = DateTime.now().add(const Duration(minutes: 5));
  }

  @override
  Widget build(BuildContext context) {
    final etat = widget.etat;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            _Bandeau(
              couleur: _orange,
              icone: Icons.notifications_active,
              titre: etat.titreRappel,
              sousTitre: 'Vérifiez chaque ingrédient, puis validez.',
              action: TextButton.icon(
                key: const ValueKey('stock-reporter'),
                style: TextButton.styleFrom(foregroundColor: Colors.black),
                onPressed: _reporter,
                icon: const Icon(Icons.snooze),
                label: const Text('Plus tard (5 min)'),
              ),
            ),
            Expanded(
              child: FormulaireReleve(
                ingredients: etat.aRelever,
                onValide: (e) => ref.read(resultatStockProvider.notifier).state = e,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bande de couleur en haut des écrans cuisine, lisible de loin.
class _Bandeau extends StatelessWidget {
  const _Bandeau({required this.couleur, required this.icone, required this.titre, this.sousTitre, this.action});

  final Color couleur;
  final IconData icone;
  final String titre;
  final String? sousTitre;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final clair = couleur == _orange;
    final texte = clair ? Colors.black : Colors.white;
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

/// Une tuile par ingrédient et un gros bouton « Valider ».
/// Occupe toute la hauteur disponible (le bouton reste en bas).
class FormulaireReleve extends ConsumerStatefulWidget {
  const FormulaireReleve({
    super.key,
    required this.ingredients,
    required this.onValide,
    this.restaurantId,
  });

  final List<EtatIngredient> ingredients;
  final void Function(EtatStockCuisine) onValide;
  final String? restaurantId;

  @override
  ConsumerState<FormulaireReleve> createState() => _FormulaireReleveState();
}

class _FormulaireReleveState extends ConsumerState<FormulaireReleve> {
  final _quantites = <String, int>{};
  final _niveaux = <String, NiveauStock>{};
  bool _envoi = false;
  String? _erreur;

  bool _rempli(EtatIngredient i) => i.parNiveau ? _niveaux.containsKey(i.id) : _quantites.containsKey(i.id);

  int get _restants => widget.ingredients.where((i) => !_rempli(i)).length;

  Future<void> _valider() async {
    final releves = <String, Object>{
      for (final i in widget.ingredients) i.id: i.parNiveau ? _niveaux[i.id]! : _quantites[i.id]!,
    };
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      final etat =
          await ref.read(etatStockCuisineProvider(widget.restaurantId).notifier).declarer(releves);
      ref.read(reportStockJusquaProvider.notifier).state = null;
      widget.onValide(etat);
    } on Failure catch (f) {
      if (mounted) setState(() => _erreur = f.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final restants = _restants;
    final tuiles = [
      for (final i in widget.ingredients)
        _TuileSaisie(
          ingredient: i,
          rempli: _rempli(i),
          child: i.parNiveau
              ? _ChoixNiveau(
                  ingredientId: i.id,
                  choisi: _niveaux[i.id],
                  onChoisi: (n) => setState(() => _niveaux[i.id] = n),
                )
              : _Compteur(
                  ingredientId: i.id,
                  unite: i.unite,
                  valeur: _quantites[i.id],
                  onChange: (v) => setState(() => v == null ? _quantites.remove(i.id) : _quantites[i.id] = v),
                ),
        ),
    ];
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            final colonnes = c.maxWidth >= 1100 ? 3 : (c.maxWidth >= 700 ? 2 : 1);
            const espace = 12.0;
            final largeur = (c.maxWidth - 24 - espace * (colonnes - 1)) / colonnes;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: espace,
                runSpacing: espace,
                children: [for (final t in tuiles) SizedBox(width: largeur, child: t)],
              ),
            );
          }),
        ),
        if (_erreur != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(_erreur!, style: TextStyle(color: theme.colorScheme.error, fontSize: 16)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: FilledButton.icon(
            key: const ValueKey('stock-valider'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(68),
              backgroundColor: _vert,
              foregroundColor: Colors.white,
              disabledBackgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
            onPressed: _envoi || restants > 0 ? null : _valider,
            icon: _envoi
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
                : Icon(restants > 0 ? Icons.touch_app : Icons.check, size: 30),
            label: Text(
              restants > 0 ? 'Encore $restants à remplir' : 'VALIDER',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ],
    );
  }
}

/// Cadre d'un ingrédient : nom en gros ; bordure verte une fois rempli.
class _TuileSaisie extends StatelessWidget {
  const _TuileSaisie({required this.ingredient, required this.rempli, required this.child});

  final EtatIngredient ingredient;
  final bool rempli;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final i = ingredient;
    final theme = Theme.of(context);
    final avant = i.releveLe == null
        ? null
        : i.parNiveau
            ? 'À ${_heure.format(i.releveLe!)} : ${i.niveau?.libelle ?? ''}'
            : 'À ${_heure.format(i.releveLe!)} : ${i.dernierReleve} · ~${i.resteEstime ?? 0} maintenant';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: rempli ? _vert : theme.colorScheme.outlineVariant, width: rempli ? 3 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  i.nom,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
                ),
              ),
              if (rempli) const Icon(Icons.check_circle, color: _vert, size: 30),
            ],
          ),
          if (avant != null) Text(avant, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// − [ 12 ] + : gros chiffres, saisie au clavier possible.
class _Compteur extends StatefulWidget {
  const _Compteur({required this.ingredientId, required this.unite, required this.valeur, required this.onChange});

  final String ingredientId;
  final String unite;
  final int? valeur;
  final ValueChanged<int?> onChange;

  @override
  State<_Compteur> createState() => _CompteurState();
}

class _CompteurState extends State<_Compteur> {
  late final _champ = TextEditingController(text: widget.valeur?.toString() ?? '');

  @override
  void dispose() {
    _champ.dispose();
    super.dispose();
  }

  void _ajouter(int delta) {
    final v = ((int.tryParse(_champ.text) ?? 0) + delta).clamp(0, 9999);
    _champ.text = '$v';
    widget.onChange(v);
  }

  Widget _bouton(IconData icone, int delta, String cle) => SizedBox(
        width: 72,
        height: 72,
        child: IconButton.filledTonal(
          key: ValueKey('$cle-${widget.ingredientId}'),
          iconSize: 38,
          onPressed: () => _ajouter(delta),
          icon: Icon(icone),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _bouton(Icons.remove, -1, 'stock-moins'),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: ValueKey('stock-champ-${widget.ingredientId}'),
                controller: _champ,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w900),
                decoration: const InputDecoration(
                  hintText: '?',
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: (t) => widget.onChange(int.tryParse(t)),
              ),
              Text(widget.unite, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        _bouton(Icons.add, 1, 'stock-plus'),
      ],
    );
  }
}

/// Trois gros boutons de couleur : Très suffisant / Suffisant / Pas assez.
class _ChoixNiveau extends StatelessWidget {
  const _ChoixNiveau({required this.ingredientId, required this.choisi, required this.onChoisi});

  final String ingredientId;
  final NiveauStock? choisi;
  final ValueChanged<NiveauStock> onChoisi;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final n in NiveauStock.values)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _bouton(n),
            ),
          ),
      ],
    );
  }

  Widget _bouton(NiveauStock n) {
    final couleur = couleurStatut(statutNiveau(n));
    final actif = choisi == n;
    final efface = choisi != null && !actif;
    return Opacity(
      opacity: efface ? 0.45 : 1,
      child: Material(
        color: actif ? couleur : couleur.withValues(alpha: 0.14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: couleur, width: 3),
        ),
        child: InkWell(
          key: ValueKey('stock-niveau-$ingredientId-${n.code}'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => onChoisi(n),
          child: SizedBox(
            height: 104,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(iconeNiveau(n), size: 40, color: actif ? Colors.white : couleur),
                const SizedBox(height: 6),
                Text(
                  n.libelle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: actif ? Colors.white : couleur,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Après le comptage : une tuile de couleur par ingrédient.
class ResultatStockCuisine extends ConsumerWidget {
  const ResultatStockCuisine({super.key, required this.etat});

  final EtatStockCuisine etat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manque = etat.ingredients.where((i) => i.statut == StatutStock.manque).toList();
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            _Bandeau(
              couleur: manque.isEmpty ? _vert : _rouge,
              icone: manque.isEmpty ? Icons.thumb_up_alt : Icons.shopping_cart_checkout,
              titre: manque.isEmpty ? 'C’est noté, ça tient' : 'À racheter : ${manque.map((i) => i.nom).join(', ')}',
              sousTitre: manque.isEmpty ? null : 'Le gérant et l’admin sont prévenus.',
            ),
            Expanded(child: GrilleEtat(ingredients: etat.ingredients)),
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                key: const ValueKey('stock-retour'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(68)),
                onPressed: () => ref.read(resultatStockProvider.notifier).state = null,
                child: const Text(
                  'RETOUR AUX COMMANDES',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grille de tuiles de couleur (cuisine et gérant).
class GrilleEtat extends StatelessWidget {
  const GrilleEtat({super.key, required this.ingredients, this.defile = true});

  final List<EtatIngredient> ingredients;

  /// false : dans une liste qui défile déjà (écran gérant).
  final bool defile;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final colonnes = c.maxWidth >= 1000 ? 4 : (c.maxWidth >= 640 ? 3 : 2);
      const espace = 10.0;
      final marge = defile ? 12.0 : 0.0;
      final largeur = (c.maxWidth - 2 * marge - espace * (colonnes - 1)) / colonnes;
      final grille = Wrap(
        spacing: espace,
        runSpacing: espace,
        children: [for (final i in ingredients) SizedBox(width: largeur, child: TuileEtat(ingredient: i))],
      );
      return defile ? SingleChildScrollView(padding: EdgeInsets.all(marge), child: grille) : grille;
    });
  }
}

/// Tuile d'état : fond de couleur, nom, mot en gros (« Ça tient », « Pas assez »).
class TuileEtat extends StatelessWidget {
  const TuileEtat({super.key, required this.ingredient});

  final EtatIngredient ingredient;

  @override
  Widget build(BuildContext context) {
    final i = ingredient;
    final couleur = couleurStatut(i.statut);
    final texte = i.statut == StatutStock.juste ? Colors.black : Colors.white;
    final details = [
      if (!i.parNiveau && i.resteEstime != null) 'Reste ~${i.resteEstime} ${i.unite}',
      if (!i.parNiveau && i.besoinMax > 0) 'Il en faut ~${i.besoinMoyen} (max ${i.besoinMax})',
      if (i.releveLe != null) '${_heure.format(i.releveLe!)}${i.relevePar == null ? '' : ' · ${i.relevePar}'}',
    ];
    return Container(
      constraints: const BoxConstraints(minHeight: 130),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: couleur, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(i.nom,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: texte),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
              Icon(
                i.parNiveau && i.niveau != null ? iconeNiveau(i.niveau!) : iconeStatut(i.statut),
                color: texte,
                size: 28,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(motStatut(i), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: texte)),
          for (final d in details)
            Text(d, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: texte.withValues(alpha: 0.9))),
        ],
      ),
    );
  }
}

/// Bandeau discret sur l'écran de travail de la cuisine : une pastille de
/// couleur par ingrédient ; un appui permet de revérifier sans attendre.
class BandeauStockCuisine extends ConsumerWidget {
  const BandeauStockCuisine({super.key, required this.etat});

  final EtatStockCuisine etat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (etat.ingredients.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('bandeau-stock-cuisine'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final i in etat.ingredients)
            ActionChip(
              backgroundColor: couleurStatut(i.statut).withValues(alpha: 0.18),
              side: BorderSide(color: couleurStatut(i.statut)),
              avatar: Icon(iconeStatut(i.statut), color: couleurStatut(i.statut), size: 18),
              label: Text(i.court, style: const TextStyle(fontWeight: FontWeight.w700)),
              onPressed: () => ouvrirComptage(context, etat.ingredients),
            ),
          if (etat.prochainCreneau != null)
            Text('Prochaine vérification ${etat.prochainCreneau}', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Vérification à la demande (bandeau cuisine ou gérant), sans sonnerie.
Future<void> ouvrirComptage(BuildContext context, List<EtatIngredient> ingredients, {String? restaurantId}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.88,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(
            children: [
              Text('Vérifier les stocks', style: Theme.of(ctx).textTheme.titleLarge),
              Expanded(
                child: FormulaireReleve(
                  ingredients: ingredients,
                  restaurantId: restaurantId,
                  onValide: (_) => Navigator.of(ctx).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );

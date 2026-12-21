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

/// Rappel repoussé par la cuisine (« Dans 5 min ») : pas de sonnerie avant.
final reportStockJusquaProvider = StateProvider<DateTime?>((ref) => null);

/// Résultat du dernier comptage, affiché en plein écran jusqu'à « Retour ».
final resultatStockProvider = StateProvider<EtatStockCuisine?>((ref) => null);

/// true si l'écran de comptage doit s'afficher en cuisine maintenant.
bool comptageAFaire(EtatStockCuisine? etat, DateTime? reportJusqua, DateTime maintenant) =>
    etat != null && etat.aControler && (reportJusqua == null || maintenant.isAfter(reportJusqua));

Color couleurStatut(StatutStock s) => switch (s) {
      StatutStock.ok => const Color(0xFF16A34A),
      StatutStock.juste => const Color(0xFFF59E0B),
      StatutStock.manque => const Color(0xFFDC2626),
      StatutStock.inconnu => const Color(0xFF71717A),
    };

IconData iconeStatut(StatutStock s) => switch (s) {
      StatutStock.ok => Icons.check_circle,
      StatutStock.juste => Icons.warning_amber_rounded,
      StatutStock.manque => Icons.error,
      StatutStock.inconnu => Icons.help_outline,
    };

// ═════════════════════════════════════════════════════════════════════════════
// Cuisine : plein écran qui sonne aux heures de contrôle (19:00, 20:00...) et
// quand beaucoup de commandes sont passées, jusqu'à ce que la cuisine dise
// combien il reste de chaque ingrédient.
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
    final theme = Theme.of(context);
    final etat = widget.etat;
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Icon(Icons.inventory_2, size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 12),
                Text(
                  etat.titreRappel,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 6),
                Text(
                  'Comptez ce qu’il reste pour finir la soirée.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 20),
                FormulaireReleve(
                  ingredients: etat.aRelever,
                  libelleBouton: 'Valider le comptage',
                  onValide: (e) => ref.read(resultatStockProvider.notifier).state = e,
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  key: const ValueKey('stock-reporter'),
                  onPressed: _reporter,
                  icon: const Icon(Icons.snooze),
                  label: const Text('Rappeler dans 5 min'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Saisie des quantités restantes, puis enregistrement.
class FormulaireReleve extends ConsumerStatefulWidget {
  const FormulaireReleve({
    super.key,
    required this.ingredients,
    required this.onValide,
    this.libelleBouton = 'Enregistrer',
    this.restaurantId,
  });

  final List<EtatIngredient> ingredients;
  final void Function(EtatStockCuisine) onValide;
  final String libelleBouton;
  final String? restaurantId;

  @override
  ConsumerState<FormulaireReleve> createState() => _FormulaireReleveState();
}

class _FormulaireReleveState extends ConsumerState<FormulaireReleve> {
  final _champs = <String, TextEditingController>{};
  bool _envoi = false;
  String? _erreur;

  TextEditingController _champ(String id) => _champs.putIfAbsent(id, TextEditingController.new);

  @override
  void dispose() {
    for (final c in _champs.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _valider() async {
    final releves = <String, int>{};
    for (final i in widget.ingredients) {
      final v = int.tryParse(_champ(i.id).text.trim());
      if (v == null || v < 0) {
        setState(() => _erreur = 'Indiquez un nombre pour « ${i.nom} » (0 s’il n’y en a plus).');
        return;
      }
      releves[i.id] = v;
    }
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final i in widget.ingredients)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(i.nom, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  if (i.produits.isNotEmpty)
                    Text(
                      'Pour : ${i.produits.take(4).join(', ')}${i.produits.length > 4 ? '…' : ''}',
                      style: theme.textTheme.bodySmall,
                    ),
                  if (i.dernierReleve != null && i.releveLe != null)
                    Text(
                      'Dernier comptage ${_heure.format(i.releveLe!)} : ${i.dernierReleve} '
                      '(environ ${i.resteEstime ?? 0} maintenant)',
                      style: theme.textTheme.bodySmall,
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    key: ValueKey('stock-champ-${i.id}'),
                    controller: _champ(i.id),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: theme.textTheme.headlineSmall,
                    decoration: InputDecoration(
                      labelText: 'Combien de ${i.unite} restent ?',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_erreur != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_erreur!, style: TextStyle(color: theme.colorScheme.error)),
          ),
        FilledButton.icon(
          key: const ValueKey('stock-valider'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: _envoi ? null : _valider,
          icon: _envoi
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.check),
          label: Text(widget.libelleBouton, style: const TextStyle(fontSize: 18)),
        ),
      ],
    );
  }
}

/// Après le comptage : peut-on tenir la soirée ? Rouge = à racheter maintenant.
class ResultatStockCuisine extends ConsumerWidget {
  const ResultatStockCuisine({super.key, required this.etat});

  final EtatStockCuisine etat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final manque = etat.ingredients.where((i) => i.statut == StatutStock.manque).toList();
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Icon(
                  manque.isEmpty ? Icons.thumb_up_alt : Icons.shopping_cart_checkout,
                  size: 56,
                  color: manque.isEmpty ? couleurStatut(StatutStock.ok) : couleurStatut(StatutStock.manque),
                ),
                const SizedBox(height: 12),
                Text(
                  manque.isEmpty ? 'Merci, c’est noté' : 'À racheter maintenant',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
                ),
                if (manque.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Le gérant est prévenu sur son tableau de bord.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                const SizedBox(height: 20),
                for (final i in etat.ingredients) LigneEtatIngredient(ingredient: i),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('stock-retour'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  onPressed: () => ref.read(resultatStockProvider.notifier).state = null,
                  child: const Text('Retour aux commandes', style: TextStyle(fontSize: 18)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Une ligne : ingrédient, reste estimé, besoin habituel et verdict.
class LigneEtatIngredient extends StatelessWidget {
  const LigneEtatIngredient({super.key, required this.ingredient, this.compacte = false});

  final EtatIngredient ingredient;
  final bool compacte;

  @override
  Widget build(BuildContext context) {
    final i = ingredient;
    final couleur = couleurStatut(i.statut);
    final theme = Theme.of(context);
    final reste = i.resteEstime == null ? 'pas compté' : 'reste environ ${i.resteEstime} ${i.unite}';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: couleur.withValues(alpha: 0.6), width: 1.5),
      ),
      child: ListTile(
        dense: compacte,
        leading: Icon(iconeStatut(i.statut), color: couleur, size: compacte ? 24 : 32),
        title: Text('${i.nom} : $reste', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          [
            i.texteVerdict,
            if (!compacte || i.statut != StatutStock.ok) i.texteBesoin,
            if (i.releveLe != null)
              'Compté à ${_heure.format(i.releveLe!)}${i.relevePar == null ? '' : ' par ${i.relevePar}'}',
          ].join('\n'),
          style: theme.textTheme.bodySmall,
        ),
      ),
    );
  }
}

/// Bandeau discret sur l'écran de travail de la cuisine : état de chaque
/// ingrédient ; un appui permet de recompter sans attendre la sonnerie.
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
              avatar: Icon(iconeStatut(i.statut), color: couleurStatut(i.statut), size: 18),
              label: Text(i.resteEstime == null ? i.nom : '${i.nom} : ${i.resteEstime}'),
              onPressed: () => ouvrirComptage(context, etat.ingredients),
            ),
          if (etat.prochainCreneau != null)
            Text('Prochain comptage ${etat.prochainCreneau}', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Comptage à la demande (bandeau cuisine ou gérant), sans sonnerie.
Future<void> ouvrirComptage(BuildContext context, List<EtatIngredient> ingredients, {String? restaurantId}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Compter les stocks', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              FormulaireReleve(
                ingredients: ingredients,
                restaurantId: restaurantId,
                onValide: (_) => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        ),
      ),
    );

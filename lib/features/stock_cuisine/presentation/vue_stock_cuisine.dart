import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/failures.dart';
import '../../../core/notifications/alertes_sonores.dart';
import '../domain/stock_cuisine.dart';
import 'controle_stock_cuisine.dart';
import 'stock_cuisine_providers.dart';

const _messageBase =
    'Le contrôle des stocks cuisine sera disponible après la mise à jour de la base (migration 090).';

// ═════════════════════════════════════════════════════════════════════════════
// Section « Stocks cuisine » (gérant et admin) : état du soir, heures de
// contrôle, et pour chaque ingrédient les plats qui l'utilisent.
// ═════════════════════════════════════════════════════════════════════════════

class VueStockCuisine extends ConsumerWidget {
  const VueStockCuisine({super.key, this.restaurantId});

  /// null = établissement de l'utilisateur connecté.
  final String? restaurantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(configStockCuisineProvider(restaurantId));
    final etat = ref.watch(etatStockCuisineProvider(restaurantId));
    return RefreshIndicator(
      onRefresh: () async {
        await ref.read(etatStockCuisineProvider(restaurantId).notifier).rafraichir();
        return ref.refresh(configStockCuisineProvider(restaurantId).future);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: config.when(
          loading: () => const [Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))],
          error: (e, _) => [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(baseStockAbsente(e) ? _messageBase : '$e', textAlign: TextAlign.center),
            ),
            if (!baseStockAbsente(e))
              TextButton(
                onPressed: () => ref.invalidate(configStockCuisineProvider(restaurantId)),
                child: const Text('Réessayer'),
              ),
          ],
          data: (c) => [
            _CarteCeSoir(etat: etat.valueOrNull, restaurantId: restaurantId),
            const SizedBox(height: 12),
            _CarteIngredients(config: c, restaurantId: restaurantId),
            const SizedBox(height: 12),
            _CarteParametres(parametres: c.parametres, restaurantId: restaurantId),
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

class _CarteCeSoir extends StatelessWidget {
  const _CarteCeSoir({required this.etat, this.restaurantId});

  final EtatStockCuisine? etat;
  final String? restaurantId;

  @override
  Widget build(BuildContext context) {
    final e = etat;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Titre(
              'Ce soir',
              sousTitre: e == null
                  ? null
                  : [
                      if (e.creneau != null) 'Dernier contrôle prévu : ${e.creneau}',
                      if (e.prochainCreneau != null) 'Prochain : ${e.prochainCreneau}',
                      'Comparé aux 4 derniers mêmes jours, jusqu’à ${e.finService ?? 'la fin du service'}',
                    ].join(' · '),
              action: e == null || e.ingredients.isEmpty
                  ? null
                  : OutlinedButton.icon(
                      onPressed: () => ouvrirComptage(context, e.ingredients, restaurantId: restaurantId),
                      icon: const Icon(Icons.fact_check),
                      label: const Text('Vérifier'),
                    ),
            ),
            if (e == null)
              const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
            else if (e.ingredients.isEmpty)
              const Text('Aucun ingrédient suivi pour l’instant : ajoutez-en ci-dessous.')
            else
              GrilleEtat(ingredients: e.ingredients, defile: false),
          ],
        ),
      ),
    );
  }
}

class _CarteIngredients extends ConsumerWidget {
  const _CarteIngredients({required this.config, this.restaurantId});

  final ConfigStockCuisine config;
  final String? restaurantId;

  void _recharger(WidgetRef ref) {
    ref.invalidate(configStockCuisineProvider(restaurantId));
    ref.read(etatStockCuisineProvider(restaurantId).notifier).rafraichir();
  }

  Future<void> _editer(BuildContext context, WidgetRef ref, IngredientConfig i) async {
    final resultat = await showDialog<IngredientConfig>(
      context: context,
      builder: (_) => DialogueIngredient(ingredient: i, produits: config.produits),
    );
    if (resultat == null || !context.mounted) return;
    try {
      await ref.read(stockCuisineRepositoryProvider).enregistrerIngredient(resultat, restaurantId: restaurantId);
      _recharger(ref);
    } catch (e) {
      if (context.mounted) _messageErreur(context, e);
    }
  }

  Future<void> _supprimer(BuildContext context, WidgetRef ref, IngredientConfig i) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ne plus suivre « ${i.nom} » ?'),
        content: const Text('Ses comptages passés seront effacés aussi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(stockCuisineRepositoryProvider).supprimerIngredient(i.id!, restaurantId: restaurantId);
      _recharger(ref);
    } catch (e) {
      if (context.mounted) _messageErreur(context, e);
    }
  }

  Future<void> _proposer(BuildContext context, WidgetRef ref) async {
    final propositions = propositionsDeBase(config.produits, existants: config.ingredients);
    if (propositions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Aucun plat shawarma ou burger trouvé : ajoutez les ingrédients à la main.'),
      ));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ingrédients proposés'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final p in propositions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('• ${p.nom} : ${p.mode == ModeComptage.niveau ? '3 niveaux' : 'nombre de ${p.unite}'}'),
                ),
              const Text('Vous pourrez ensuite tout modifier : plats, façon de vérifier, quantités.'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ajouter')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final repo = ref.read(stockCuisineRepositoryProvider);
      for (final p in propositions) {
        await repo.enregistrerIngredient(p, restaurantId: restaurantId);
      }
      _recharger(ref);
    } catch (e) {
      if (context.mounted) _messageErreur(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Titre(
              'Ingrédients suivis',
              sousTitre: 'Pour chaque ingrédient, les plats qui l’utilisent et combien par plat.',
              action: IconButton.filledTonal(
                key: const ValueKey('stock-ajouter-ingredient'),
                tooltip: 'Ajouter un ingrédient',
                onPressed: () => _editer(context, ref, const IngredientConfig(nom: '')),
                icon: const Icon(Icons.add),
              ),
            ),
            if (config.ingredients.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Aucun ingrédient pour l’instant.'),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      key: const ValueKey('stock-proposer'),
                      onPressed: () => _proposer(context, ref),
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Proposer : pains, viande, mayonnaise, chou, huile'),
                    ),
                  ],
                ),
              ),
            for (final i in config.ingredients)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(i.actif ? Icons.inventory_2 : Icons.inventory_2_outlined,
                    color: i.actif ? theme.colorScheme.primary : theme.disabledColor),
                title: Row(
                  children: [
                    Flexible(child: Text('${i.nom}${i.actif ? '' : ' · en pause'}')),
                    const SizedBox(width: 8),
                    _BadgeMode(i),
                  ],
                ),
                subtitle: Text(
                  i.produits.isEmpty
                      ? 'Aucun plat lié'
                      : i.produits
                          .map((p) => p.portions == 1 ? p.nom : '${p.nom} ×${_nombre(p.portions)}')
                          .join(', '),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => _editer(context, ref, i),
                trailing: IconButton(
                  tooltip: 'Supprimer',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _supprimer(context, ref, i),
                ),
              ),
            if (config.ingredients.isNotEmpty &&
                propositionsDeBase(config.produits, existants: config.ingredients).isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _proposer(context, ref),
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Ajouter les ingrédients de base manquants'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BadgeMode extends StatelessWidget {
  const _BadgeMode(this.i);

  final IngredientConfig i;

  @override
  Widget build(BuildContext context) {
    final niveau = i.mode == ModeComptage.niveau;
    final couleur = niveau ? const Color(0xFF7C3AED) : const Color(0xFF0891B2);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: couleur),
      ),
      child: Text(
        niveau ? '3 niveaux' : 'Nombre de ${i.unite}',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: couleur),
      ),
    );
  }
}

String _nombre(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString().replaceAll('.', ',');

/// Création / modification d'un ingrédient et de ses plats.
class DialogueIngredient extends StatefulWidget {
  const DialogueIngredient({super.key, required this.ingredient, required this.produits});

  final IngredientConfig ingredient;
  final List<ProduitCuisine> produits;

  @override
  State<DialogueIngredient> createState() => _DialogueIngredientState();
}

class _DialogueIngredientState extends State<DialogueIngredient> {
  late final _nom = TextEditingController(text: widget.ingredient.nom);
  late final _unite = TextEditingController(text: widget.ingredient.unite);
  final _recherche = TextEditingController();
  late bool _actif = widget.ingredient.actif;
  late ModeComptage _mode = widget.ingredient.mode;
  late final Map<String, ProduitIngredient> _choisis = {
    for (final p in widget.ingredient.produits) p.produitId: p,
  };
  String? _erreur;

  @override
  void dispose() {
    _nom.dispose();
    _unite.dispose();
    _recherche.dispose();
    super.dispose();
  }

  void _valider() {
    if (_nom.text.trim().isEmpty) {
      setState(() => _erreur = 'Donnez un nom (ex. Pain shawarma).');
      return;
    }
    if (_choisis.isEmpty) {
      setState(() => _erreur = 'Cochez au moins un plat qui utilise cet ingrédient.');
      return;
    }
    Navigator.pop(
      context,
      IngredientConfig(
        id: widget.ingredient.id,
        nom: _nom.text.trim(),
        unite: _unite.text.trim().isEmpty ? 'portions' : _unite.text.trim(),
        mode: _mode,
        actif: _actif,
        produits: _choisis.values.toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtre = _recherche.text.trim().toLowerCase();
    final visibles = [
      for (final p in widget.produits)
        if (filtre.isEmpty || p.nom.toLowerCase().contains(filtre) || _choisis.containsKey(p.id)) p,
    ]..sort((a, b) {
        final ca = _choisis.containsKey(a.id) ? 0 : 1;
        final cb = _choisis.containsKey(b.id) ? 0 : 1;
        return ca != cb ? ca - cb : a.nom.compareTo(b.nom);
      });
    return AlertDialog(
      title: Text(widget.ingredient.id == null ? 'Nouvel ingrédient' : 'Modifier l’ingrédient'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('ingredient-nom'),
              controller: _nom,
              decoration: const InputDecoration(labelText: 'Nom (ex. Pain shawarma, Viande, Mayonnaise)'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<ModeComptage>(
              key: const ValueKey('ingredient-mode'),
              segments: const [
                ButtonSegment(
                  value: ModeComptage.quantite,
                  icon: Icon(Icons.pin),
                  label: Text('Compter le nombre'),
                ),
                ButtonSegment(
                  value: ModeComptage.niveau,
                  icon: Icon(Icons.traffic),
                  label: Text('3 niveaux'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (m) => setState(() => _mode = m.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _mode == ModeComptage.niveau
                    ? 'La cuisine choisit Très suffisant, Suffisant ou Pas assez. « Pas assez » prévient le gérant et l’admin.'
                    : 'La cuisine donne le nombre restant ; l’app le compare aux ventes habituelles.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (_mode == ModeComptage.quantite)
              TextField(
                key: const ValueKey('ingredient-unite'),
                controller: _unite,
                decoration: const InputDecoration(
                  labelText: 'Ce que la cuisine compte',
                  helperText: 'pains, portions… (1 portion = ce qu’il faut pour 1 plat)',
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Suivi actif'),
              value: _actif,
              onChanged: (v) => setState(() => _actif = v),
            ),
            TextField(
              controller: _recherche,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Chercher un plat'),
            ),
            const SizedBox(height: 4),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in visibles)
                    CheckboxListTile(
                      key: ValueKey('ingredient-plat-${p.id}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: _choisis.containsKey(p.id),
                      title: Text(p.nom),
                      subtitle: _choisis.containsKey(p.id)
                          ? Row(
                              children: [
                                const Text('Par plat : '),
                                SizedBox(
                                  width: 64,
                                  child: TextFormField(
                                    initialValue: _nombre(_choisis[p.id]!.portions),
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                                    onChanged: (v) {
                                      final n = double.tryParse(v.replaceAll(',', '.'));
                                      if (n != null && n > 0) {
                                        _choisis[p.id] = _choisis[p.id]!.avecPortions(n);
                                      }
                                    },
                                  ),
                                ),
                              ],
                            )
                          : Text(p.activite),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _choisis[p.id] = ProduitIngredient(produitId: p.id, nom: p.nom);
                        } else {
                          _choisis.remove(p.id);
                        }
                      }),
                    ),
                ],
              ),
            ),
            if (_erreur != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erreur!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(key: const ValueKey('ingredient-enregistrer'), onPressed: _valider, child: const Text('Enregistrer')),
      ],
    );
  }
}

class _CarteParametres extends ConsumerStatefulWidget {
  const _CarteParametres({required this.parametres, this.restaurantId});

  final ParametresStock parametres;
  final String? restaurantId;

  @override
  ConsumerState<_CarteParametres> createState() => _CarteParametresState();
}

class _CarteParametresState extends ConsumerState<_CarteParametres> {
  late List<String> _heures = [...widget.parametres.heures];
  late final _rappel = TextEditingController(text: '${widget.parametres.rappelApresPortions}');
  late final _seuil = TextEditingController(text: '${widget.parametres.seuilBas}');
  late final _fin = TextEditingController(text: widget.parametres.finService);
  final _nouvelle = TextEditingController();
  bool _envoi = false;

  @override
  void dispose() {
    _rappel.dispose();
    _seuil.dispose();
    _fin.dispose();
    _nouvelle.dispose();
    super.dispose();
  }

  void _ajouterHeure() {
    final h = heureNormalisee(_nouvelle.text);
    if (h == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Heure invalide (ex. 18:30)')));
      return;
    }
    setState(() {
      _heures = {..._heures, h}.toList()..sort();
      _nouvelle.clear();
    });
  }

  Future<void> _enregistrer() async {
    final fin = heureNormalisee(_fin.text);
    if (fin == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Heure de fin invalide (ex. 23:59)')));
      return;
    }
    setState(() => _envoi = true);
    try {
      await ref.read(stockCuisineRepositoryProvider).enregistrerParametres(
            ParametresStock(
              heures: _heures,
              rappelApresPortions: int.tryParse(_rappel.text) ?? 0,
              seuilBas: int.tryParse(_seuil.text) ?? 0,
              finService: fin,
            ),
            restaurantId: widget.restaurantId,
          );
      ref.invalidate(configStockCuisineProvider(widget.restaurantId));
      ref.read(etatStockCuisineProvider(widget.restaurantId).notifier).rafraichir();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Réglages enregistrés')));
      }
    } catch (e) {
      if (mounted) _messageErreur(context, e);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Titre('Quand la cuisine doit compter',
                sousTitre: 'L’application cuisine sonne à ces heures pour tous les ingrédients, jusqu’à la vérification.'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final h in _heures)
                  InputChip(label: Text(h), onDeleted: () => setState(() => _heures = [..._heures]..remove(h))),
                if (_heures.isEmpty) const Text('Aucune heure : pas de sonnerie programmée.'),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('stock-nouvelle-heure'),
                    controller: _nouvelle,
                    decoration: const InputDecoration(hintText: 'Ajouter une heure (ex. 18:30)'),
                    onSubmitted: (_) => _ajouterHeure(),
                  ),
                ),
                IconButton(onPressed: _ajouterHeure, icon: const Icon(Icons.add_alarm)),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _rappel,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Faire recompter après combien de plats vendus',
                helperText: 'Ingrédients comptés en nombre, selon les commandes qui arrivent (0 = jamais)',
              ),
            ),
            TextField(
              controller: _seuil,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Sonner aussi quand il en reste moins de',
                helperText: 'Ingrédients comptés en nombre : reste estimé d’après les ventes',
              ),
            ),
            TextField(
              controller: _fin,
              decoration: const InputDecoration(labelText: 'Fin du service (pour comparer les ventes)'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('stock-enregistrer-reglages'),
              onPressed: _envoi ? null : _enregistrer,
              child: const Text('Enregistrer les réglages'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Carte du tableau de bord gérant : ce qui risque de manquer ce soir.
/// Masquée tant qu'aucun ingrédient n'est suivi (ou base pas à jour).
class CarteStockCuisine extends ConsumerWidget {
  const CarteStockCuisine({super.key, this.onOuvrir, this.restaurantId});

  final VoidCallback? onOuvrir;
  final String? restaurantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Nouvel ingrédient qui manque : bip + notification au gérant.
    ref.listen(etatStockCuisineProvider(restaurantId), (avant, apres) {
      final deja = {
        for (final i in avant?.valueOrNull?.ingredients ?? const <EtatIngredient>[])
          if (i.statut == StatutStock.manque) i.id,
      };
      final nouveaux = (apres.valueOrNull?.ingredients ?? const <EtatIngredient>[])
          .where((i) => i.statut == StatutStock.manque && !deja.contains(i.id))
          .toList();
      if (avant?.valueOrNull == null || nouveaux.isEmpty) return;
      final sons = ref.read(alertesSonoresProvider);
      sons.bip();
      sons.notifier(
        titre: '📦 Stock cuisine : ${nouveaux.map((i) => i.nom).join(', ')}',
        corps: nouveaux.first.texteVerdict,
      );
    });
    final etat = ref.watch(etatStockCuisineProvider(restaurantId)).valueOrNull;
    if (etat == null || etat.ingredients.isEmpty) return const SizedBox.shrink();
    final aVoir = [
      ...etat.enAlerte,
      ...etat.ingredients.where((i) => i.statut == StatutStock.inconnu && etat.creneau != null),
    ];
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey('carte-stock-cuisine'),
      child: InkWell(
        onTap: onOuvrir,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.inventory_2),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      aVoir.isEmpty ? 'Stocks cuisine : tout tient ce soir' : 'Stocks cuisine à surveiller',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (onOuvrir != null) const Icon(Icons.chevron_right),
                ],
              ),
              if (aVoir.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    etat.ingredients.map((i) => i.court).join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                )
              else ...[
                const SizedBox(height: 6),
                GrilleEtat(ingredients: aVoir, defile: false),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

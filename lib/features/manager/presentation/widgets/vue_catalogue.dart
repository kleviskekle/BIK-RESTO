import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:image_picker/image_picker.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/utils/emojis_produits.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/image_produit.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../controllers/manager_providers.dart';

/// Formulaire article : ajouter automatiquement l'émoji suggéré au nom
/// (préférence gardée pendant la session).
final autoEmojiProvider = StateProvider<bool>((ref) => true);

/// Catalogue : articles de toutes les catégories, création / modification /
/// suppression par le manager.
class VueCatalogue extends ConsumerWidget {
  const VueCatalogue({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogue = ref.watch(catalogueProvider);

    return RefreshIndicator(
      onRefresh: () => ref.refresh(catalogueProvider.future),
      child: catalogue.when(
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [
          Padding(padding: const EdgeInsets.all(32), child: Text('$e', textAlign: TextAlign.center)),
        ]),
        data: (activites) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final a in activites)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _CarteActivite(activite: a, toutes: activites),
              ),
          ],
        ),
      ),
    );
  }
}

class _CarteActivite extends StatelessWidget {
  const _CarteActivite({required this.activite, required this.toutes});

  final ActiviteCatalogue activite;
  final List<ActiviteCatalogue> toutes;

  void _ouvrir(BuildContext context, ArticleCatalogue article) => showDialog<void>(
        context: context,
        builder: (_) => DialogueArticle(article: article, activites: toutes),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = activite;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.nom, style: theme.textTheme.titleMedium),
                      Text(
                        '${a.libellePoste} · '
                        '${a.visibleService ? 'vendu par les serveuses' : 'vente au comptoir uniquement'}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _ouvrir(context, ArticleCatalogue(activiteId: a.id, nom: '', prix: 0)),
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter'),
                ),
              ],
            ),
            const Divider(),
            if (a.articles.isEmpty)
              const Padding(padding: EdgeInsets.all(8), child: Text('Aucun article.'))
            else
              for (final p in a.articles)
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.only(right: 8),
                  leading: ImageProduit(url: p.imageUrl, activite: a.nom, taille: 40, rayon: 8),
                  onTap: () => _ouvrir(context, p),
                  title: Text(
                    p.nom,
                    style: TextStyle(
                      decoration: p.enVente ? null : TextDecoration.lineThrough,
                    ),
                  ),
                  subtitle: Text([
                    if (!p.enVente) 'hors vente',
                    if (p.suiviStock) 'stock : ${p.stock}',
                  ].join(' · ')),
                  trailing: Text(
                    Fcfa.formater(p.prix),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class DialogueArticle extends ConsumerStatefulWidget {
  const DialogueArticle({super.key, required this.article, required this.activites});

  final ArticleCatalogue article;
  final List<ActiviteCatalogue> activites;

  @override
  ConsumerState<DialogueArticle> createState() => _DialogueArticleState();
}

class _DialogueArticleState extends ConsumerState<DialogueArticle> {
  late final _nom = TextEditingController(text: widget.article.nom);
  late final _prix = TextEditingController(text: widget.article.prix > 0 ? '${widget.article.prix}' : '');
  late final _stock = TextEditingController(text: '${widget.article.stock}');
  late String _activiteId = widget.article.activiteId;
  late bool _enVente = widget.article.enVente;
  late bool _suiviStock = widget.article.suiviStock;
  late final _image = TextEditingController(text: widget.article.imageUrl ?? '');
  bool _envoi = false;
  bool _televersement = false;
  String? _erreurImage;

  String get _nomActivite => widget.activites.where((a) => a.id == _activiteId).firstOrNull?.nom ?? '';

  /// Choisit une photo, la réduit (800 px, qualité 80) et l'envoie dans le
  /// stockage Supabase ; le lien obtenu remplit le champ image.
  Future<void> _choisirImage() async {
    setState(() => _erreurImage = null);
    final XFile? fichier;
    try {
      fichier = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 80,
      );
    } catch (e) {
      setState(() => _erreurImage = 'Impossible d’ouvrir les images : $e');
      return;
    }
    if (fichier == null || !mounted) return;
    setState(() => _televersement = true);
    try {
      final nom = fichier.name.contains('.') ? fichier.name : '${fichier.name}.jpg';
      final url = await ref
          .read(actionsManagerProvider)
          .televerserImage(await fichier.readAsBytes(), nom.split('.').last);
      if (mounted) setState(() => _image.text = url);
    } on Failure catch (f) {
      if (mounted) setState(() => _erreurImage = f.message);
    } finally {
      if (mounted) setState(() => _televersement = false);
    }
  }

  bool get _nouveau => widget.article.id == null;
  int? get _prixSaisi => int.tryParse(_prix.text);
  int get _stockSaisi => int.tryParse(_stock.text) ?? 0;
  bool get _valide => nomSansEmoji(_nom.text).length >= 2 && (_prixSaisi ?? 0) > 0;

  // --- Émoji du produit (suggéré d'après le nom, enregistré dans le nom) ---
  bool _debut = true;
  String? _choix;

  List<String> get _suggestions => suggererEmojisProduit(_nom.text, _nomActivite);
  String? get _emojiPropose => _choix ?? _suggestions.firstOrNull;

  /// Nom enregistré : avec l'émoji proposé si l'auto-insertion est active.
  String get _nomFinal {
    final nom = _nom.text.trim();
    final emoji = _emojiPropose;
    // (reconstruit par le ref.watch du commutateur)
    if (!ref.read(autoEmojiProvider) || emojiDuNom(nom) != null || emoji == null) return nom;
    if (nomSansEmoji(nom).length < 2) return nom;
    return insererEmoji(nom, emoji, debut: _debut);
  }

  void _inserer(String emoji) {
    final texte = insererEmoji(_nom.text, emoji, debut: _debut);
    setState(() {
      _choix = emoji;
      _nom.value = TextEditingValue(text: texte, selection: TextSelection.collapsed(offset: texte.length));
    });
  }

  void _retirerEmoji() {
    ref.read(autoEmojiProvider.notifier).state = false;
    setState(() => _nom.text = nomSansEmoji(_nom.text));
  }

  void _changerPosition(bool debut) {
    final actuel = emojiDuNom(_nom.text);
    setState(() => _debut = debut);
    if (actuel != null) _inserer(actuel);
  }

  Future<void> _ouvrirSelecteur() async {
    final emoji = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: GridView.extent(
          key: const ValueKey('selecteur-emojis'),
          maxCrossAxisExtent: 52,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          shrinkWrap: true,
          children: [
            for (final e in tousLesEmojis)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => Navigator.pop(context, e),
                child: Center(child: Text(e, style: const TextStyle(fontSize: 26))),
              ),
          ],
        ),
      ),
    );
    if (emoji != null && mounted) _inserer(emoji);
  }

  List<Widget> _champNom(BuildContext context) {
    final suggestions = _suggestions;
    final actuel = emojiDuNom(_nom.text);
    final propose = _emojiPropose;
    final auto = ref.watch(autoEmojiProvider);
    final nomFinal = _nomFinal;
    final discret = Theme.of(context).colorScheme.onSurfaceVariant;
    return [
      TextField(
        key: const ValueKey('champ-nom-article'),
        controller: _nom,
        autofocus: _nouveau,
        maxLength: 100,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Nom',
          border: const OutlineInputBorder(),
          // Bouton émoji : insère l'émoji sélectionné (ou ouvre le sélecteur)
          suffixIcon: IconButton(
            key: const ValueKey('bouton-emoji'),
            tooltip: propose == null ? 'Choisir un émoji' : 'Insérer $propose ${_debut ? 'au début' : 'à la fin'}',
            onPressed: propose == null ? _ouvrirSelecteur : () => _inserer(propose),
            icon: propose == null
                ? const Icon(Icons.add_reaction_outlined)
                : Text(propose, style: const TextStyle(fontSize: 22)),
          ),
        ),
      ),
      // Suggestions en temps réel d'après le nom (ou la catégorie)
      Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final e in suggestions)
            ChoiceChip(
              key: ValueKey('suggestion-$e'),
              label: Text(e, style: const TextStyle(fontSize: 18)),
              visualDensity: VisualDensity.compact,
              showCheckmark: false,
              selected: actuel == e,
              onSelected: (_) => _inserer(e),
            ),
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.emoji_emotions_outlined, size: 18),
            label: const Text('Plus'),
            onPressed: _ouvrirSelecteur,
          ),
          if (actuel != null)
            ActionChip(
              key: const ValueKey('sans-emoji'),
              visualDensity: VisualDensity.compact,
              label: const Text('Sans émoji'),
              onPressed: _retirerEmoji,
            ),
        ],
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: Text('Position de l’émoji',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: discret)),
          ),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: true, label: Text('Début')),
              ButtonSegment(value: false, label: Text('Fin')),
            ],
            selected: {_debut},
            onSelectionChanged: (s) => _changerPosition(s.first),
          ),
        ],
      ),
      SwitchListTile(
        key: const ValueKey('auto-emoji'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Ajouter automatiquement l’émoji au nom du produit'),
        subtitle: nomFinal != _nom.text.trim() ? Text('Sera enregistré : $nomFinal') : null,
        value: auto,
        onChanged: (v) => ref.read(autoEmojiProvider.notifier).state = v,
      ),
      const SizedBox(height: 4),
    ];
  }

  @override
  void dispose() {
    _nom.dispose();
    _prix.dispose();
    _stock.dispose();
    _image.dispose();
    super.dispose();
  }

  Future<void> _enregistrer() async {
    final nomFinal = _nomFinal;
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsManagerProvider).enregistrerArticle(ArticleCatalogue(
            id: widget.article.id,
            activiteId: _activiteId,
            nom: nomFinal,
            prix: _prixSaisi!,
            enVente: _enVente,
            suiviStock: _suiviStock,
            stock: _stockSaisi,
            imageUrl: _image.text.trim(),
          )),
      messageSucces: _nouveau ? 'Article « $nomFinal » créé' : 'Article enregistré',
    );
    if (!mounted) return;
    setState(() => _envoi = false);
    if (ok) Navigator.pop(context);
  }

  Future<void> _supprimer() async {
    final confirme = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Supprimer « ${widget.article.nom} » ?'),
        content: const Text(
          'S’il a déjà été vendu, il sera archivé : retiré de la carte, '
          'mais conservé dans l’historique des commandes.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Retour')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirme != true || !mounted) return;
    setState(() => _envoi = true);
    final messager = ScaffoldMessenger.of(context);
    var archive = false;
    final ok = await executerAction(
      context,
      ref,
      () async => archive = await ref.read(actionsManagerProvider).supprimerArticle(widget.article),
    );
    if (!mounted) return;
    setState(() => _envoi = false);
    if (ok) {
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(archive
              ? '« ${widget.article.nom} » archivé (déjà vendu, historique conservé)'
              : '« ${widget.article.nom} » supprimé'),
        ));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_nouveau ? 'Nouvel article' : 'Modifier l’article'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Image : aperçu (vignette par défaut si vide), envoi, lien
              Row(
                children: [
                  ImageProduit(url: _image.text, activite: _nomActivite, taille: 72, rayon: 12),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _televersement || _envoi ? null : _choisirImage,
                          icon: _televersement
                              ? const SizedBox.square(
                                  dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.add_photo_alternate_outlined),
                          label: Text(_televersement ? 'Envoi…' : 'Choisir une image'),
                        ),
                        if (_image.text.trim().isNotEmpty)
                          TextButton.icon(
                            onPressed: _televersement ? null : () => setState(_image.clear),
                            icon: const Icon(Icons.hide_image_outlined),
                            label: const Text('Retirer'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _image,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Lien de l’image (facultatif)',
                  hintText: 'https://… ou assets/images/biere.png',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              if (_erreurImage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_erreurImage!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _activiteId,
                decoration: const InputDecoration(labelText: 'Catégorie', border: OutlineInputBorder()),
                items: [
                  for (final a in widget.activites) DropdownMenuItem(value: a.id, child: Text(a.nom)),
                ],
                onChanged: (v) => setState(() => _activiteId = v ?? _activiteId),
              ),
              const SizedBox(height: 12),
              ..._champNom(context),
              TextField(
                controller: _prix,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Prix de vente',
                  suffixText: 'FCFA',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('En vente'),
                value: _enVente,
                onChanged: (v) => setState(() => _enVente = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Suivre le stock'),
                subtitle: const Text('Vente bloquée quand le stock est épuisé'),
                value: _suiviStock,
                onChanged: (v) => setState(() => _suiviStock = v),
              ),
              if (_suiviStock)
                TextField(
                  controller: _stock,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Stock actuel (unités)',
                    border: OutlineInputBorder(),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (!_nouveau)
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

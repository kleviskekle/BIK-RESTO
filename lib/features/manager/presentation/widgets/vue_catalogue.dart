import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/emojis_produits.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../../../shared/widgets/image_produit.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../controllers/manager_providers.dart';

/// Préférence émoji gardée pendant la session.
final autoEmojiProvider = StateProvider<bool>((ref) => true);

// ---------------------------------------------------------------------------
// Postes qui exigent le suivi de stock
// ---------------------------------------------------------------------------
bool _stockObligatoire(String poste) => poste == 'bar' || poste == 'glacier';

// ---------------------------------------------------------------------------
// Widget principal : liste des activités + articles
// ---------------------------------------------------------------------------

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
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text('$e', textAlign: TextAlign.center),
          ),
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

// ---------------------------------------------------------------------------
// Carte d'une activité (catégorie) avec ses articles
// ---------------------------------------------------------------------------

class _CarteActivite extends StatelessWidget {
  const _CarteActivite({required this.activite, required this.toutes});

  final ActiviteCatalogue activite;
  final List<ActiviteCatalogue> toutes;

  void _ouvrir(BuildContext context, ArticleCatalogue article) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => PageArticle(article: article, activites: toutes),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = activite;
    final avecStock = _stockObligatoire(a.poste);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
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
                onPressed: () =>
                    _ouvrir(context, ArticleCatalogue(activiteId: a.id, nom: '', prix: 0)),
                icon: const Icon(Icons.add),
                label: const Text('Ajouter'),
              ),
            ]),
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
                        decoration: p.enVente ? null : TextDecoration.lineThrough),
                  ),
                  subtitle: Text([
                    if (!p.enVente) 'hors vente',
                    // Badge stock pour Bar & Glacier
                    if (avecStock || p.suiviStock)
                      'stock : ${p.stock}${p.stock == 0 ? ' ⚠️' : ''}',
                    // Marge si prix d'achat renseigné
                    if (p.prixAchat > 0) 'marge : ${p.margePct} %',
                  ].join(' · ')),
                  trailing: Text(
                    Fcfa.formater(p.prix),
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Page plein écran : créer / modifier un article
// ---------------------------------------------------------------------------

class PageArticle extends ConsumerStatefulWidget {
  const PageArticle({super.key, required this.article, required this.activites});

  final ArticleCatalogue article;
  final List<ActiviteCatalogue> activites;

  @override
  ConsumerState<PageArticle> createState() => _PageArticleState();
}

class _PageArticleState extends ConsumerState<PageArticle> {
  // Champs
  late final _nom = TextEditingController(text: widget.article.nom);
  late final _prixVente = TextEditingController(
      text: widget.article.prix > 0 ? '${widget.article.prix}' : '');
  late final _prixAchat = TextEditingController(
      text: widget.article.prixAchat > 0 ? '${widget.article.prixAchat}' : '');
  late final _stock = TextEditingController(text: '${widget.article.stock}');
  late final _image = TextEditingController(text: widget.article.imageUrl ?? '');

  late String _activiteId = widget.article.activiteId;
  late bool _enVente = widget.article.enVente;
  late bool _suiviStock = widget.article.suiviStock;

  bool _envoi = false;
  bool _televersement = false;
  String? _erreurImage;

  // Émoji
  bool _debut = true;
  String? _choix;

  // ── Helpers ──────────────────────────────────────────────────────────────

  bool get _nouveau => widget.article.id == null;

  ActiviteCatalogue? get _activiteSelectionnee =>
      widget.activites.where((a) => a.id == _activiteId).firstOrNull;

  String get _nomActivite => _activiteSelectionnee?.nom ?? '';

  bool get _stockExige => _stockObligatoire(_activiteSelectionnee?.poste ?? '');

  int? get _prixVenteSaisi => int.tryParse(_prixVente.text.replaceAll(' ', ''));
  int? get _prixAchatSaisi => int.tryParse(_prixAchat.text.replaceAll(' ', ''));
  int get _stockSaisi => int.tryParse(_stock.text) ?? 0;

  bool get _valide {
    if (nomSansEmoji(_nom.text).length < 2) return false;
    if ((_prixVenteSaisi ?? 0) <= 0) return false;
    if ((_prixAchatSaisi ?? 0) <= 0) return false; // obligatoire pour tous
    if (_stockExige && _stockSaisi < 0) return false;
    return true;
  }

  // Bénéfice temps réel
  int? get _beneficeEstime {
    final v = _prixVenteSaisi;
    final a = _prixAchatSaisi;
    if (v == null || a == null) return null;
    return v - a;
  }

  int? get _margePct {
    final v = _prixVenteSaisi;
    final b = _beneficeEstime;
    if (v == null || b == null || v == 0) return null;
    return ((b / v) * 100).round();
  }

  // ── Émoji ─────────────────────────────────────────────────────────────────

  List<String> get _suggestions => suggererEmojisProduit(_nom.text, _nomActivite);
  String? get _emojiPropose => _choix ?? _suggestions.firstOrNull;

  String get _nomFinal {
    final nom = _nom.text.trim();
    final emoji = _emojiPropose;
    if (!ref.read(autoEmojiProvider) || emojiDuNom(nom) != null || emoji == null) return nom;
    if (nomSansEmoji(nom).length < 2) return nom;
    return insererEmoji(nom, emoji, debut: _debut);
  }

  void _inserer(String emoji) {
    final texte = insererEmoji(_nom.text, emoji, debut: _debut);
    setState(() {
      _choix = emoji;
      _nom.value =
          TextEditingValue(text: texte, selection: TextSelection.collapsed(offset: texte.length));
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

  Future<void> _ouvrirSelecteurEmoji() async {
    final emoji = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: GridView.extent(
          maxCrossAxisExtent: 52,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          shrinkWrap: true,
          children: [
            for (final e in tousLesEmojis)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => Navigator.pop(ctx, e),
                child: Center(child: Text(e, style: const TextStyle(fontSize: 26))),
              ),
          ],
        ),
      ),
    );
    if (emoji != null && mounted) _inserer(emoji);
  }

  // ── Image ─────────────────────────────────────────────────────────────────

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
      setState(() => _erreurImage = 'Impossible d\'ouvrir les images : $e');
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

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> _enregistrer() async {
    final nomFinal = _nomFinal;
    setState(() => _envoi = true);
    // Activer suiviStock automatiquement pour Bar/Glacier
    final effectifSuiviStock = _stockExige ? true : _suiviStock;
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsManagerProvider).enregistrerArticle(ArticleCatalogue(
            id: widget.article.id,
            activiteId: _activiteId,
            nom: nomFinal,
            prix: _prixVenteSaisi!,
            prixAchat: _prixAchatSaisi ?? 0,
            enVente: _enVente,
            suiviStock: effectifSuiviStock,
            stock: _stockSaisi,
            imageUrl: _image.text.trim().isEmpty ? null : _image.text.trim(),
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
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer « ${widget.article.nom} » ?'),
        content: const Text(
            'S\'il a déjà été vendu, il sera archivé : retiré de la carte, '
            'mais conservé dans l\'historique des commandes.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Retour')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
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
      () async {
        archive = await ref.read(actionsManagerProvider).supprimerArticle(widget.article);
      },
    );
    if (!mounted) return;
    setState(() => _envoi = false);
    if (ok) {
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(archive
              ? '« ${widget.article.nom} » archivé (historique conservé)'
              : '« ${widget.article.nom} » supprimé'),
        ));
      Navigator.pop(context);
    }
  }

  // ── Dispose ───────────────────────────────────────────────────────────────

  @override
  void dispose() {
    _nom.dispose();
    _prixVente.dispose();
    _prixAchat.dispose();
    _stock.dispose();
    _image.dispose();
    super.dispose();
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final suggestions = _suggestions;
    final actuel = emojiDuNom(_nom.text);
    final propose = _emojiPropose;
    final auto = ref.watch(autoEmojiProvider);
    final nomFinal = _nomFinal;
    final discret = couleurs.onSurfaceVariant;

    final benefice = _beneficeEstime;
    final marge = _margePct;
    final couleurBenefice = benefice == null
        ? discret
        : benefice > 0
            ? Neon.emeraude
            : Neon.crimson;

    return Scaffold(
      appBar: AppBar(
        title: Text(_nouveau ? 'Nouvel article' : 'Modifier l\'article'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (!_nouveau)
            IconButton(
              icon: Icon(Icons.delete_outline, color: couleurs.error),
              tooltip: 'Supprimer',
              onPressed: _envoi ? null : _supprimer,
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Image ────────────────────────────────────────────────────
            Row(children: [
              ImageProduit(
                  url: _image.text, activite: _nomActivite, taille: 80, rayon: 14),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _televersement || _envoi ? null : _choisirImage,
                      icon: _televersement
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(_televersement ? 'Envoi…' : 'Choisir une image'),
                    ),
                    if (_image.text.trim().isNotEmpty)
                      TextButton.icon(
                        onPressed: _televersement
                            ? null
                            : () => setState(_image.clear),
                        icon: const Icon(Icons.hide_image_outlined, size: 16),
                        label: const Text('Retirer'),
                      ),
                  ],
                ),
              ),
            ]),
            if (_erreurImage != null) ...[
              const SizedBox(height: 6),
              Text(_erreurImage!,
                  style: TextStyle(color: couleurs.error, fontSize: 12)),
            ],
            const SizedBox(height: 16),

            // ── Catégorie ────────────────────────────────────────────────
            DropdownButtonFormField<String>(
              initialValue: _activiteId,
              decoration: const InputDecoration(
                  labelText: 'Catégorie', border: OutlineInputBorder()),
              items: [
                for (final a in widget.activites)
                  DropdownMenuItem(value: a.id, child: Text(a.nom)),
              ],
              onChanged: (v) => setState(() => _activiteId = v ?? _activiteId),
            ),
            const SizedBox(height: 16),

            // ── Nom + émoji ──────────────────────────────────────────────
            TextField(
              controller: _nom,
              autofocus: _nouveau,
              maxLength: 100,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Nom de l\'article',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: propose == null
                      ? 'Choisir un émoji'
                      : 'Insérer $propose',
                  onPressed: propose == null
                      ? _ouvrirSelecteurEmoji
                      : () => _inserer(propose),
                  icon: propose == null
                      ? const Icon(Icons.add_reaction_outlined)
                      : Text(propose, style: const TextStyle(fontSize: 22)),
                ),
              ),
            ),
            // Suggestions émoji
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final e in suggestions)
                  ChoiceChip(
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
                  onPressed: _ouvrirSelecteurEmoji,
                ),
                if (actuel != null)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('Sans émoji'),
                    onPressed: _retirerEmoji,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text('Position de l\'émoji',
                    style: TextStyle(fontSize: 13, color: discret)),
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
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ajouter automatiquement l\'émoji au nom'),
              subtitle: nomFinal != _nom.text.trim()
                  ? Text('Sera enregistré : $nomFinal')
                  : null,
              value: auto,
              onChanged: (v) => ref.read(autoEmojiProvider.notifier).state = v,
            ),
            const SizedBox(height: 8),

            // ── Prix d'achat + Prix de vente (OBLIGATOIRES pour tous) ────
            const _SectionLabel(label: 'Tarification', icone: Icons.payments_outlined),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _prixAchat,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Prix d\'achat *',
                    suffixText: 'FCFA',
                    border: const OutlineInputBorder(),
                    errorText: _prixAchat.text.isNotEmpty &&
                            (_prixAchatSaisi ?? 0) <= 0
                        ? 'Invalide'
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _prixVente,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Prix de vente *',
                    suffixText: 'FCFA',
                    border: const OutlineInputBorder(),
                    errorText: _prixVente.text.isNotEmpty &&
                            (_prixVenteSaisi ?? 0) <= 0
                        ? 'Invalide'
                        : null,
                  ),
                ),
              ),
            ]),
            // Aperçu bénéfice temps réel
            if (benefice != null) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: couleurBenefice.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: couleurBenefice.withValues(alpha: 0.30)),
                ),
                child: Row(children: [
                  Icon(
                    benefice > 0
                        ? Icons.trending_up
                        : Icons.trending_down,
                    color: couleurBenefice,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Bénéfice : ${Fcfa.formater(benefice)} / unité',
                      style: TextStyle(
                          color: couleurBenefice,
                          fontWeight: FontWeight.w600,
                          fontSize: 13),
                    ),
                  ),
                  if (marge != null)
                    Text(
                      'Marge $marge %',
                      style: TextStyle(
                          color: couleurBenefice,
                          fontSize: 12,
                          fontWeight: FontWeight.w700),
                    ),
                ]),
              ),
            ],
            const SizedBox(height: 16),

            // ── Stock (obligatoire Bar/Glacier, optionnel sinon) ─────────
            const _SectionLabel(
                label: 'Stock', icone: Icons.inventory_2_outlined),
            const SizedBox(height: 10),
            if (_stockExige) ...[
              // Bar & Glacier : champ obligatoire + explication
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: Neon.ambre.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Neon.ambre.withValues(alpha: 0.35)),
                ),
                child: Row(children: [
                  const Icon(Icons.info_outline, color: Neon.ambre, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Le suivi de stock est automatiquement activé pour les catégories Bar et Glacier.',
                      style: TextStyle(
                          color: Neon.ambre.withValues(alpha: 0.90),
                          fontSize: 12),
                    ),
                  ),
                ]),
              ),
              TextField(
                controller: _stock,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Quantité en stock *',
                  suffixText: 'unités',
                  border: OutlineInputBorder(),
                  helperText:
                      'Ce stock sera décrémenté automatiquement à chaque vente.',
                ),
              ),
            ] else ...[
              // Autres catégories : optionnel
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
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Stock actuel (unités)',
                    border: OutlineInputBorder(),
                    helperText:
                        'Décrémenté automatiquement à chaque vente.',
                  ),
                ),
            ],
            const SizedBox(height: 16),

            // ── Disponibilité ────────────────────────────────────────────
            const _SectionLabel(
                label: 'Disponibilité', icone: Icons.toggle_on_outlined),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('En vente'),
              subtitle: const Text('Visible et commandable en salle'),
              value: _enVente,
              onChanged: (v) => setState(() => _enVente = v),
            ),

            // ── Lien image (avancé) ──────────────────────────────────────
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Lien image (avancé)',
                  style: TextStyle(
                      fontSize: 13,
                      color: discret,
                      fontWeight: FontWeight.w600)),
              children: [
                TextField(
                  controller: _image,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'URL ou chemin assets/',
                    hintText: 'https://… ou assets/images/biere.png',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),

      // ── Bouton enregistrer collé en bas ─────────────────────────────────
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton.icon(
            onPressed: _valide && !_envoi ? _enregistrer : null,
            icon: _envoi
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2,
                        color: Colors.white))
                : const Icon(Icons.check),
            label: Text(_nouveau ? 'Créer l\'article' : 'Enregistrer les modifications'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Widget label de section
// ---------------------------------------------------------------------------

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, required this.icone});
  final String label;
  final IconData icone;

  @override
  Widget build(BuildContext context) {
    final couleur = Theme.of(context).colorScheme.primary;
    return Row(children: [
      Icon(icone, size: 16, color: couleur),
      const SizedBox(width: 6),
      Text(
        label.toUpperCase(),
        style: TextStyle(
          color: couleur,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
      const SizedBox(width: 10),
      const Expanded(child: Divider()),
    ]);
  }
}

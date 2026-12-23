import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../manager/domain/entities/suggestion_manager_entities.dart';
import '../../../manager/presentation/controllers/manager_providers.dart';
import '../../domain/entities/menu_du_moment.dart';
import '../../domain/entities/suggestion.dart';
import '../../domain/services/accroche_orale.dart';
import '../controllers/suggestion_providers.dart';
import 'gain_pourboire.dart';
import 'visuel_article.dart';

const _orange = Neutres.ambre;

/// Palette adaptée au thème (clair côté serveuse, sombre côté manager).
class _Palette {
  _Palette(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    sombre = Theme.of(context).brightness == Brightness.dark;
    carte = sombre ? Neon.carteHaute : Colors.white;
    texte = cs.onSurface;
    gris = cs.onSurfaceVariant;
    bordure = sombre ? Neon.bordure : Neutres.zinc200;
  }
  late final bool sombre;
  late final Color carte;
  late final Color texte;
  late final Color gris;
  late final Color bordure;
}

/// Écran « Top » : vitrine mobile qui pousse à proposer.
/// - Menus du moment (visuel généré du combo, commission, bouton Proposer)
/// - Articles populaires en grille (filtre par activité, bouton +)
///
/// [onAjouter] / [onProposerMenu] : null = lecture seule (manager).
class VueTopSuggestions extends ConsumerStatefulWidget {
  const VueTopSuggestions({super.key, this.onAjouter, this.onProposerMenu});

  final void Function(String produitId)? onAjouter;
  final void Function(MenuDuMoment menu)? onProposerMenu;

  @override
  ConsumerState<VueTopSuggestions> createState() => _VueTopSuggestionsState();
}

class _VueTopSuggestionsState extends ConsumerState<VueTopSuggestions> {
  String? _activite;

  bool get _serveuse => widget.onAjouter != null;

  Future<void> _rafraichir() async {
    ref.invalidate(menusDuMomentProvider);
    ref.invalidate(topProduitsSuggestionsProvider);
    await ref.read(topProduitsSuggestionsProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    // Même vitrine partout (serveuse, manager, admin) : claire, sauf si
    // l'utilisateur a choisi le mode sombre.
    if (AppTheme.mode == ModeAffichage.sombre) {
      return ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Builder(builder: _contenu),
      );
    }
    return Theme(
      data: AppTheme.ambiance(Ambiance.serveuse),
      child: ColoredBox(
        color: Neutres.fond,
        child: Builder(builder: _contenu),
      ),
    );
  }

  Widget _contenu(BuildContext context) {
    final pal = _Palette(context);
    final top = ref.watch(topProduitsSuggestionsProvider);
    final menus = ref.watch(menusDuMomentProvider);
    final liste = top.valueOrNull ?? const <TopProduitSuggestion>[];
    final activites = <String>{for (final p in liste) p.activiteNom}.toList();
    final filtres = _activite == null ? liste : liste.where((p) => p.activiteNom == _activite).toList();
    // Menus : avec un filtre, ceux qui contiennent un article de l'activité
    // (« Bieres » montre les plats + bière, « Glaces » les plats + glace...).
    final tousMenus = menus.valueOrNull ?? const <MenuDuMoment>[];
    final m = _activite == null ? tousMenus : tousMenus.where((x) => x.contientActivite(_activite!)).toList();

    return RefreshIndicator(
      color: _orange,
      onRefresh: _rafraichir,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _EnTete(pal: pal, serveuse: _serveuse)),

          // ── Filtres par activité ─────────────────────────────────────
          if (activites.length > 1)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  children: [
                    _ChipActivite(
                      libelle: 'Tous',
                      actif: _activite == null,
                      pal: pal,
                      onTap: () => setState(() => _activite = null),
                    ),
                    for (final a in activites)
                      _ChipActivite(
                        libelle: a,
                        emoji: emojiArticle(a, familleDepuisNoms(a, '')),
                        actif: _activite == a,
                        pal: pal,
                        onTap: () => setState(() => _activite = a),
                      ),
                  ],
                ),
              ),
            ),

          // ── Menus du moment ──────────────────────────────────────────
          ...m.isEmpty
                ? const <Widget>[]
                : [
                    SliverToBoxAdapter(
                      child: _TitreSection(
                        titre: 'Menus du moment',
                        sous: 'À proposer en premier · ${m.length} menu${m.length > 1 ? 's' : ''}',
                        pal: pal,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 312,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: m.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 12),
                          itemBuilder: (_, i) => _CarteMenu(
                            menu: m[i],
                            pal: pal,
                            onProposer: widget.onProposerMenu,
                          ),
                        ),
                      ),
                    ),
                  ],

          // ── Articles populaires ──────────────────────────────────────
          SliverToBoxAdapter(
            child: _TitreSection(
              titre: 'Articles populaires',
              pal: pal,
              action: _MenuCritere(pal: pal),
            ),
          ),
          ...top.when(
            loading: () => const [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator(color: _orange)),
                ),
              ),
            ],
            error: (e, _) => [
              SliverToBoxAdapter(
                child: _Message(
                  pal: pal,
                  texte: '$e',
                  action: TextButton(onPressed: _rafraichir, child: const Text('Réessayer')),
                ),
              ),
            ],
            data: (_) => filtres.isEmpty
                ? [
                    SliverToBoxAdapter(
                      child: _Message(
                        pal: pal,
                        texte: 'Aucun article à mettre en avant pour le moment.\n'
                            'Le classement se remplit avec les ventes.',
                      ),
                    ),
                  ]
                : [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      sliver: SliverGrid(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          mainAxisExtent: 236,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (_, i) => _CarteArticle(
                            produit: filtres[i],
                            rang: liste.indexOf(filtres[i]) + 1,
                            pal: pal,
                            onAjouter: widget.onAjouter,
                          ),
                          childCount: filtres.length,
                        ),
                      ),
                    ),
                  ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// En-tête : accroche + compteur de gains (serveuse)
// ─────────────────────────────────────────────────────────────────────────────

class _EnTete extends ConsumerWidget {
  const _EnTete({required this.pal, required this.serveuse});
  final _Palette pal;
  final bool serveuse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = serveuse ? ref.watch(walletProvider).valueOrNull : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              style: TextStyle(
                color: pal.texte,
                fontSize: 24,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
              children: const [
                TextSpan(text: 'Proposez plus,\n'),
                TextSpan(text: 'gagnez plus ', style: TextStyle(color: _orange)),
                TextSpan(text: '🔥'),
              ],
            ),
          ),
          if (wallet != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Neon.emeraude.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.savings_rounded, size: 18, color: Neon.emeraude),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      wallet.aObjectif
                          ? "+${Fcfa.formater(wallet.commissionsAujourdhui)} aujourd'hui · ${wallet.messageObjectif}"
                          : "+${Fcfa.formater(wallet.commissionsAujourdhui)} de commissions aujourd'hui",
                      style: const TextStyle(
                        color: Neon.emeraude,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChipActivite extends StatelessWidget {
  const _ChipActivite({
    required this.libelle,
    required this.actif,
    required this.pal,
    required this.onTap,
    this.emoji,
  });
  final String libelle;
  final String? emoji;
  final bool actif;
  final _Palette pal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: actif ? _orange : pal.carte,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: actif ? _orange : pal.bordure),
            ),
            child: Text(
              emoji == null ? libelle : '$emoji  ${AccrocheOrale.nomLisible(libelle)}',
              style: TextStyle(
                color: actif ? Colors.white : pal.texte,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitreSection extends StatelessWidget {
  const _TitreSection({required this.titre, required this.pal, this.sous, this.action});
  final String titre;
  final String? sous;
  final _Palette pal;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titre,
                    style: TextStyle(color: pal.texte, fontSize: 16, fontWeight: FontWeight.w800)),
                if (sous != null)
                  Text(sous!, style: TextStyle(color: pal.gris, fontSize: 12)),
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class _MenuCritere extends ConsumerWidget {
  const _MenuCritere({required this.pal});
  final _Palette pal;

  static const _criteres = {
    'conversion': 'Meilleur taux de oui',
    'commission': 'Meilleure commission',
    'ventes': 'Plus vendus',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final critere = ref.watch(critereTopProduitsProvider);
    return PopupMenuButton<String>(
      initialValue: critere,
      tooltip: 'Trier',
      onSelected: (v) => ref.read(critereTopProduitsProvider.notifier).state = v,
      itemBuilder: (_) => [
        for (final e in _criteres.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_criteres[critere] ?? 'Trier',
                style: const TextStyle(color: _orange, fontSize: 12, fontWeight: FontWeight.w700)),
            const Icon(Icons.expand_more, size: 18, color: _orange),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Carte « Menu du moment »
// ─────────────────────────────────────────────────────────────────────────────

String _phraseMenu(MenuDuMoment m) {
  final plat = AccrocheOrale.nomLisible(m.plat.nom).toLowerCase();
  final ajouts = m.items.map((i) => AccrocheOrale.nomLisible(i.nom).toLowerCase()).toList();
  final liste = ajouts.length <= 1
      ? ajouts.join()
      : '${ajouts.sublist(0, ajouts.length - 1).join(', ')} et ${ajouts.last}';
  final prix = Fcfa.formater(m.prixMenu);
  if (m.items.length == 1) {
    final ajout = ajouts.first;
    switch (m.genre) {
      case GenreMenu.biere:
        return 'Avec votre $plat, une $ajout bien fraîche ? Le tout à $prix.';
      case GenreMenu.boisson:
        return 'Je vous mets un $ajout bien frais avec votre $plat ? Le tout à $prix.';
      case GenreMenu.dessert:
        return m.mode == ModeMenu.emporter
            ? 'Je vous ajoute une $ajout à emporter avec votre $plat ? Le tout à $prix.'
            : 'Et pour finir, une petite $ajout après votre $plat ? Le tout à $prix.';
      case GenreMenu.duo:
      case GenreMenu.trio:
      case null:
        break;
    }
  }
  return m.repasComplet
      ? 'Avec votre $plat, je vous mets $liste ? Le repas complet est à $prix.'
      : 'Votre $plat avec $liste, ça vous tente ? Le tout à $prix.';
}

class _CarteMenu extends StatelessWidget {
  const _CarteMenu({required this.menu, required this.pal, required this.onProposer});
  final MenuDuMoment menu;
  final _Palette pal;
  final void Function(MenuDuMoment)? onProposer;

  @override
  Widget build(BuildContext context) {
    final noms = menu.tous.map((a) => AccrocheOrale.nomLisible(a.nom)).join(' + ');
    return SizedBox(
      width: 280,
      child: Material(
        color: pal.carte,
        elevation: pal.sombre ? 0 : 3,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _ouvrirFiche(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              VisuelMenu(menu: menu, hauteur: 140),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      noms,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: pal.texte, fontSize: 14, fontWeight: FontWeight.w800),
                    ),
                    if (menu.mode != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            menu.mode == ModeMenu.emporter
                                ? Icons.shopping_bag_outlined
                                : Icons.restaurant_rounded,
                            size: 14,
                            color: pal.gris,
                          ),
                          const SizedBox(width: 4),
                          Text(menu.mode!.libelle,
                              style: TextStyle(
                                  color: pal.gris, fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(Fcfa.formater(menu.prixMenu),
                            style: TextStyle(
                                color: pal.texte, fontSize: 15, fontWeight: FontWeight.w800)),
                        const Spacer(),
                        if (menu.commissionFcfa > 0)
                          _Pastille(
                            texte: '+${Fcfa.formater(menu.commissionFcfa)} ${onProposer != null ? 'pour vous' : 'de commission'}',
                            couleur: Neon.emeraude,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (onProposer != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _orange,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(40),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => _ouvrirFiche(context),
                    icon: const Icon(Icons.record_voice_over_rounded, size: 18),
                    label: const Text('Proposer ce menu',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                )
              else
                const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  void _ouvrirFiche(BuildContext context) {
    HapticFeedback.selectionClick();
    _ouvrirFicheProposition(
      context,
      pal: pal,
      visuel: VisuelMenu(menu: menu, hauteur: 170),
      titre: menu.mode == null ? menu.libelle : '${menu.libelle} · ${menu.mode!.libelle.toLowerCase()}',
      lignes: [
        for (final a in menu.tous) (AccrocheOrale.nomLisible(a.nom), Fcfa.formater(a.prix)),
      ],
      prix: menu.prixMenu,
      commission: menu.commissionFcfa,
      phrase: _phraseMenu(menu),
      libelleBouton: 'Le client accepte — ajouter le menu',
      onAccepter: onProposer == null ? null : () => onProposer!(menu),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Carte article (grille)
// ─────────────────────────────────────────────────────────────────────────────

class _CarteArticle extends StatelessWidget {
  const _CarteArticle({
    required this.produit,
    required this.rang,
    required this.pal,
    required this.onAjouter,
  });
  final TopProduitSuggestion produit;
  final int rang;
  final _Palette pal;
  final void Function(String)? onAjouter;

  /// 1 à 5 étoiles : taux de « oui » réel (si assez d'affichages).
  int? get _etoiles => produit.nbAffiches >= 5
      ? (1 + produit.tauxConversionPercent / 20).floor().clamp(1, 5)
      : null;

  @override
  Widget build(BuildContext context) {
    final famille = familleDepuisNoms(produit.activiteNom, produit.nom);
    final etoiles = _etoiles;
    return Material(
      color: pal.carte,
      elevation: pal.sombre ? 0 : 2,
      shadowColor: Colors.black12,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _ouvrirFiche(context, famille),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (rang <= 3)
                    Text(const ['🥇', '🥈', '🥉'][rang - 1], style: const TextStyle(fontSize: 16)),
                  const Spacer(),
                  if (produit.aCommission)
                    _Pastille(
                      texte: Fcfa.compacter(produit.commissionMoyCfa),
                      couleur: Neon.emeraude,
                    ),
                ],
              ),
              Expanded(
                child: Center(
                  child: Hero(
                    tag: 'top-${produit.produitId}',
                    child: VisuelArticle(
                      nom: produit.nom,
                      famille: famille,
                      imageUrl: produit.imageUrl,
                      taille: 92,
                    ),
                  ),
                ),
              ),
              Text(
                AccrocheOrale.nomLisible(produit.nom),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: pal.texte, fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              if (etoiles != null)
                Row(
                  children: [
                    for (var i = 0; i < 5; i++)
                      Icon(
                        i < etoiles ? Icons.star_rounded : Icons.star_outline_rounded,
                        size: 13,
                        color: _orange,
                      ),
                    const SizedBox(width: 4),
                    Text('${produit.tauxConversionPercent} % de oui',
                        style: TextStyle(color: pal.gris, fontSize: 10)),
                  ],
                )
              else
                Text('🔥 Très demandé', style: TextStyle(color: pal.gris, fontSize: 11)),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          Fcfa.formater(produit.prix),
                          style: TextStyle(color: pal.texte, fontSize: 13, fontWeight: FontWeight.w800),
                        ),
                        GainPourboire(prix: produit.prix, produitId: produit.produitId),
                      ],
                    ),
                  ),
                  if (onAjouter != null)
                    SizedBox(
                      width: 32,
                      height: 32,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: 'Ajouter au panier',
                        style: IconButton.styleFrom(
                          side: const BorderSide(color: _orange),
                          foregroundColor: _orange,
                          shape: const CircleBorder(),
                        ),
                        icon: const Icon(Icons.add, size: 18),
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          onAjouter!(produit.produitId);
                        },
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _ouvrirFiche(BuildContext context, FamilleArticle famille) {
    HapticFeedback.selectionClick();
    _ouvrirFicheProposition(
      context,
      pal: pal,
      visuel: Container(
        height: 170,
        alignment: Alignment.center,
        color: pal.sombre ? Neon.carte : const Color(0xFFFFF7ED),
        child: VisuelArticle(
          nom: produit.nom,
          famille: famille,
          imageUrl: produit.imageUrl,
          taille: 130,
        ),
      ),
      titre: AccrocheOrale.nomLisible(produit.nom),
      lignes: const [],
      prix: produit.prix,
      commission: produit.commissionMoyCfa,
      phrase: produit.accroche,
      libelleBouton: 'Le client accepte — ajouter',
      onAccepter: onAjouter == null ? null : () => onAjouter!(produit.produitId),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Fiche « proposer au client » (bottom sheet)
// ─────────────────────────────────────────────────────────────────────────────

void _ouvrirFicheProposition(
  BuildContext context, {
  required _Palette pal,
  required Widget visuel,
  required String titre,
  required List<(String, String)> lignes,
  required int prix,
  required int commission,
  required String phrase,
  required String libelleBouton,
  required VoidCallback? onAccepter,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: pal.carte,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            visuel,
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(titre,
                            style: TextStyle(
                                color: pal.texte, fontSize: 20, fontWeight: FontWeight.w800)),
                      ),
                      Text(Fcfa.formater(prix),
                          style: TextStyle(
                              color: pal.texte, fontSize: 18, fontWeight: FontWeight.w800)),
                    ],
                  ),
                  for (final (nom, p) in lignes)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Expanded(
                              child: Text(nom, style: TextStyle(color: pal.gris, fontSize: 13))),
                          Text(p, style: TextStyle(color: pal.gris, fontSize: 13)),
                        ],
                      ),
                    ),
                  if (phrase.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _orange.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _orange.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.record_voice_over_rounded, size: 16, color: _orange),
                              SizedBox(width: 6),
                              Text('À DIRE AU CLIENT',
                                  style: TextStyle(
                                      color: _orange,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text('« $phrase »',
                              style: TextStyle(
                                  color: pal.texte,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35)),
                        ],
                      ),
                    ),
                  ],
                  if (commission > 0) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.savings_rounded, color: Neon.emeraude, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '+${Fcfa.formater(commission)} pour vous, créditée à l\'encaissement',
                            style: const TextStyle(
                                color: Neon.emeraude, fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (onAccepter != null) ...[
                    const SizedBox(height: 18),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _orange,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        Navigator.of(ctx).pop();
                        onAccepter();
                      },
                      child: Text(libelleBouton,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text('Le client refuse', style: TextStyle(color: pal.gris)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────

class _Pastille extends StatelessWidget {
  const _Pastille({required this.texte, required this.couleur});
  final String texte;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: couleur.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(texte,
            style: TextStyle(color: couleur, fontSize: 11, fontWeight: FontWeight.w800)),
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.pal, required this.texte, this.action});
  final _Palette pal;
  final String texte;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            const Text('🍽️', style: TextStyle(fontSize: 44)),
            const SizedBox(height: 12),
            Text(texte, textAlign: TextAlign.center, style: TextStyle(color: pal.gris, fontSize: 13)),
            if (action != null) action!,
          ],
        ),
      );
}

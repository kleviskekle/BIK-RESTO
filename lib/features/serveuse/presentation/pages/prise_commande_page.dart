import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/notifications/alertes_sonores.dart';
import '../../../../core/router/app_router.dart';
import '../../../../shared/domain/alertes_commandes.dart';
import '../../../../shared/widgets/notifications.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/texte.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/confirmation_sortie.dart';
import '../../../../shared/widgets/ecran_module.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../../equipe/presentation/barre_objectif.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/commande.dart';
import '../../domain/entities/produit.dart';
import '../controllers/prise_commande_providers.dart';
import '../widgets/bandeau_mes_ventes.dart';
import '../widgets/barre_panier.dart';
import '../widgets/detail_panier_sheet.dart';
import '../widgets/mes_commandes_vue.dart';
import '../widgets/tuile_produit.dart';
import '../widgets/choix_type_commande.dart';
import '../widgets/validation_commande_sheet.dart';
import '../widgets/verrou_recuperation.dart';

/// Interface 1 — Mobile serveuses : prise de commande ultra-rapide.
class PriseCommandePage extends ConsumerStatefulWidget {
  const PriseCommandePage({super.key});

  @override
  ConsumerState<PriseCommandePage> createState() => _PriseCommandePageState();
}

class _PriseCommandePageState extends ConsumerState<PriseCommandePage> {
  int _onglet = 0;
  final _detecteur = DetecteurTransitions();

  /// Alertes sur ses commandes, reçues en temps réel :
  /// en préparation -> bandeau + bip ; prête -> l'écran de récupération
  /// s'affiche de lui-même et sonne/vibre en boucle jusqu'au glissement.
  void _alerter(List<AlerteCommande> alertes) {
    if (alertes.isEmpty || !mounted) return;
    final sons = ref.read(alertesSonoresProvider);
    final pretes = alertes.where((a) => a.alerte == TypeAlerte.prete).toList();
    final enPreparation = alertes.where((a) => a.alerte == TypeAlerte.enPreparation).toList();

    if (enPreparation.isNotEmpty) {
      if (pretes.isEmpty) sons.bip();
      afficherBandeau(
        context,
        icone: Icons.local_fire_department,
        couleur: const Color(0xFFB45309),
        message: enPreparation.length == 1
            ? '${enPreparation.single.libelleNumero} en préparation'
            : '${enPreparation.length} commandes en préparation',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Surveillé ici pour que le panier survive au changement d'onglet.
    final nbArticles = ref.watch(panierProvider.select((p) => p.nbArticles));
    // Temps réel + compteur : actifs sur les deux onglets.
    ref.watch(synchroServeuseProvider);
    final mesCommandes = ref.watch(mesCommandesProvider).valueOrNull ?? const <CommandeResume>[];
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final role = session is EmployeConnecte ? session.employe.role : null;
    ref.listen(mesCommandesProvider, (_, suivant) {
      final liste = suivant.valueOrNull;
      if (liste == null) return;
      _alerter(_detecteur.analyser([
        for (final c in liste) EtatCommande(c.id, c.numero, c.type, c.statut),
      ]));
    });

    // Verrou de récupération pour tout vendeur (serveuse, brochettier,
    // manager au comptoir) : l'écran de préparation n'a plus de bouton
    // « Remise au client », la remise se confirme ici par glissement.
    final aRecuperer = commandesARecuperer(mesCommandes);
    // Bouton retour : onglet « Mes commandes » -> « Commande » ; brochettier /
    // manager -> leur interface ; sinon confirmation de sortie.
    final retourRole = retourVersAccueil(context, ref, Routes.serveuse);
    if (aRecuperer.isNotEmpty) {
      return ConfirmationSortie(
        onRetour: retourRole,
        child: AmbianceRole(
          ambiance: Ambiance.serveuse,
          child: Scaffold(body: VerrouRecuperation(aRecuperer: aRecuperer)),
        ),
      );
    }

    // Ambiance : POS chaleureux ; vente au grill aux couleurs du brochettier.
    return ConfirmationSortie(
      onRetour: _onglet != 0 ? () => setState(() => _onglet = 0) : retourRole,
      child: AmbianceRole(
      ambiance: role == RoleEmploye.brochettier ? Ambiance.grill : Ambiance.serveuse,
      child: EcranModule(
        titre: _onglet == 0
            ? switch (role) {
                // Nom de l'établissement (profil choisi à la configuration de l'appareil).
                RoleEmploye.serveuse => session is EmployeConnecte ? session.restaurant.nom : 'Nouvelle commande',
                RoleEmploye.brochettier => 'Vente Brochettes',
                _ => 'Vente au comptoir',
              }
            : 'Mes commandes',
        actions: [
          // Brochettier : retour à son écran de préparation ; manager / admin : à leur interface.
          if (role != null && role != RoleEmploye.serveuse)
            IconButton(
              tooltip: role == RoleEmploye.brochettier ? 'Écran de préparation' : 'Retour au tableau de bord',
              icon: Icon(
                  role == RoleEmploye.brochettier ? Icons.outdoor_grill_outlined : Icons.dashboard_outlined),
              onPressed: () => context.go(accueilPour(role)),
            ),
        ],
        corps: Column(
          children: [
            // Objectif collectif : compact pendant la prise de commande.
            BarreObjectif(compacte: _onglet == 0),
            BandeauMesVentes(onTap: _onglet == 0 ? () => setState(() => _onglet = 1) : null),
            Expanded(child: _onglet == 0 ? const _PanneauCommande() : const MesCommandesVue()),
          ],
        ),
        // Navigation épurée : fond blanc, fine ligne de séparation en haut.
        barreNavigation: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
          ),
          child: NavigationBar(
            selectedIndex: _onglet,
            height: 64,
            onDestinationSelected: (i) => setState(() => _onglet = i),
            destinations: [
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: nbArticles > 0 && _onglet != 0,
                  label: Text('$nbArticles'),
                  child: const Icon(Icons.add_shopping_cart_outlined),
                ),
                selectedIcon: const _IconeActive(Icons.add_shopping_cart),
                label: 'Commande',
              ),
              const NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined),
                selectedIcon: _IconeActive(Icons.receipt_long),
                label: 'Mes commandes',
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// Onglet actif : icône pleine (couleur du thème) + petit point en dessous.
class _IconeActive extends StatelessWidget {
  const _IconeActive(this.icone);

  final IconData icone;

  @override
  Widget build(BuildContext context) {
    final couleur = IconTheme.of(context).color ?? Theme.of(context).colorScheme.primary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone),
        const SizedBox(height: 3),
        DecoratedBox(
          decoration: BoxDecoration(color: couleur, shape: BoxShape.circle),
          child: const SizedBox.square(dimension: 4),
        ),
      ],
    );
  }
}

class _PanneauCommande extends ConsumerStatefulWidget {
  const _PanneauCommande();

  @override
  ConsumerState<_PanneauCommande> createState() => _PanneauCommandeState();
}

class _PanneauCommandeState extends ConsumerState<_PanneauCommande> {
  String? _activiteId; // null = toutes

  /// « Valider » : 1) choix Sur place / À emporter (fenêtre dédiée),
  /// 2) résumé + « Envoyer en cuisine ».
  Future<void> _valider() async {
    final messager = ScaffoldMessenger.of(context);
    final type = await choisirTypeCommande(context);
    if (type == null || !mounted) return; // retour au panier
    ref.read(panierProvider.notifier).changerType(type);
    // Le panier est vidé après l'envoi : on note avant s'il s'agit d'une vente directe.
    final panierDirect = ref.read(panierProvider).venteDirecte;
    final creee = await showModalBottomSheet<CommandeCreee>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const ValidationCommandeSheet(),
    );
    if (creee == null) return;
    final session = ref.read(sessionControllerProvider).valueOrNull;
    final venteDirecte =
        panierDirect || (session is EmployeConnecte && session.employe.role == RoleEmploye.brochettier);
    final numero = creee.numero == null ? '' : ' n°${creee.numero}';
    messager
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(
          venteDirecte
              ? 'Vente$numero encaissée · ${Fcfa.formater(creee.total)}'
              : 'Commande$numero envoyée en cuisine · ${Fcfa.formater(creee.total)}',
        ),
      ));
  }

  void _ouvrirDetail() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const DetailPanierSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final panier = ref.watch(panierProvider);
    final produits = ref.watch(produitsProvider);

    // Le type (sur place / à emporter) se choisit à la validation.
    // La barre « Valider » flotte au-dessus de la grille (qui défile dessous).
    return Stack(
      children: [
        Positioned.fill(
          child: produits.when(
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => _Message(
              texte: '$e',
              action: 'Réessayer',
              onAction: () => ref.invalidate(produitsProvider),
            ),
            data: (liste) => liste.isEmpty
                ? _Message(
                    texte: 'Aucun produit en vente dans cet établissement.',
                    action: 'Actualiser',
                    onAction: () => ref.invalidate(produitsProvider),
                  )
                : _Carte(
                    produits: liste,
                    activiteId: _activiteId,
                    onActivite: (id) => setState(() => _activiteId = id),
                  ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: SafeArea(
            top: false,
            child: BarrePanier(
              panier: panier,
              onDetail: _ouvrirDetail,
              onValider: _valider,
            ),
          ),
        ),
      ],
    );
  }
}

/// Recherche instantanée + filtres par activité + grille des produits.
class _Carte extends ConsumerStatefulWidget {
  const _Carte({required this.produits, required this.activiteId, required this.onActivite});

  final List<Produit> produits;
  final String? activiteId;
  final ValueChanged<String?> onActivite;

  @override
  ConsumerState<_Carte> createState() => _CarteState();
}

class _CarteState extends ConsumerState<_Carte> {
  final _recherche = TextEditingController();

  @override
  void dispose() {
    _recherche.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final produits = widget.produits;
    final activiteId = widget.activiteId;
    final onActivite = widget.onActivite;
    final panier = ref.watch(panierProvider);
    final ctrl = ref.read(panierProvider.notifier);

    final activites = <String, String>{
      for (final p in produits) p.activiteId: p.activiteNom,
    };
    final filtreActif = activiteId != null && activites.containsKey(activiteId);
    final recherche = _recherche.text;
    // Filtrage en temps réel : catégorie + nom (sans accents ni majuscules).
    final visibles = produits
        .where((p) => !filtreActif || p.activiteId == activiteId)
        .where((p) => recherche.trim().isEmpty || Texte.correspond(p.nom, recherche))
        .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: TextField(
            controller: _recherche,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Rechercher un article…',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: recherche.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Effacer la recherche',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(_recherche.clear),
                    ),
              isDense: true,
              filled: true,
              fillColor: Theme.of(context).colorScheme.surfaceContainerLowest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
              ),
            ),
          ),
        ),
        if (activites.length > 1)
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                _Filtre(libelle: 'Tout', actif: !filtreActif, onTap: () => onActivite(null)),
                for (final a in activites.entries)
                  _Filtre(
                    libelle: a.value,
                    actif: filtreActif && a.key == activiteId,
                    onTap: () => onActivite(a.key),
                  ),
              ],
            ),
          ),
        if (visibles.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                recherche.trim().isEmpty
                    ? 'Aucun article.'
                    : 'Aucun article ne correspond à « ${recherche.trim()} ».',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.refresh(produitsProvider.future),
              child: LayoutBuilder(
                builder: (context, contraintes) => GridView.builder(
                  // Bas : la dernière rangée défile au-dessus de la barre flottante « Valider ».
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: colonnesCarte(contraintes.maxWidth),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    // Hauteur fixe plutôt qu'un ratio : le contenu (miniature, nom sur
                    // 2 lignes, stock, prix, boutons − / +) tient quelle que soit la largeur.
                    mainAxisExtent: TuileProduit.hauteur(MediaQuery.textScalerOf(context)),
                  ),
                  itemCount: visibles.length,
                  itemBuilder: (_, i) {
                    final p = visibles[i];
                    return TuileProduit(
                      produit: p,
                      quantite: panier.quantiteDe(p.id),
                      onAjouter: () => ctrl.ajouter(p),
                      onRetirer: () => ctrl.retirer(p.id),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Colonnes de la carte : 2 sur téléphone (portrait), 3 sur petite tablette
/// ou téléphone en paysage, 4 sur tablette / grand écran.
@visibleForTesting
int colonnesCarte(double largeur) => largeur < 560
    ? 2
    : largeur < 840
        ? 3
        : 4;

/// Filtre de catégorie en pilule : active en fond sombre (#18181B) et texte
/// blanc ; inactives en gris clair (#F4F4F5), sans bordure.
class _Filtre extends StatelessWidget {
  const _Filtre({required this.libelle, required this.actif, required this.onTap});

  final String libelle;
  final bool actif;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(libelle),
        selected: actif,
        showCheckmark: false,
        shape: const StadiumBorder(),
        side: BorderSide.none,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        backgroundColor: couleurs.secondaryContainer,
        selectedColor: couleurs.secondary,
        labelStyle: TextStyle(
          fontSize: 14,
          color: actif ? couleurs.onSecondary : couleurs.onSurfaceVariant,
          fontWeight: actif ? FontWeight.w600 : FontWeight.w500,
        ),
        onSelected: (_) {
          HapticFeedback.selectionClick();
          onTap();
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.texte, required this.action, required this.onAction});

  final String texte;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(texte, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onAction, child: Text(action)),
          ],
        ),
      ),
    );
  }
}

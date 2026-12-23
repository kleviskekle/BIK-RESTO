import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/notifications/alertes_sonores.dart';
import '../../../../core/router/app_router.dart';
import '../../../../shared/domain/alertes_commandes.dart';
import '../../../../shared/widgets/notifications.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/mode_affichage.dart';
import '../../../../core/utils/texte.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/confirmation_sortie.dart';
import '../../../../shared/widgets/ecran_module.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../../manager/domain/entities/catalogue_entities.dart';
import '../../../manager/presentation/controllers/manager_providers.dart';
import '../../../manager/presentation/widgets/vue_catalogue.dart';

import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/commande.dart';
import '../../domain/entities/menu_du_moment.dart';
import '../../domain/entities/panier.dart';
import '../../domain/entities/produit.dart';
import '../controllers/annonces_pourboire.dart';
import '../controllers/pourboire_providers.dart';
import '../controllers/prise_commande_providers.dart';
import '../controllers/suggestion_providers.dart';
import '../../domain/entities/suggestion.dart';
import '../widgets/popup_suggestion.dart';
import '../widgets/vue_wallet.dart';
import '../widgets/bandeau_mes_ventes.dart';
import '../widgets/barre_panier.dart';
import '../widgets/detail_panier_sheet.dart';
import '../widgets/mes_commandes_vue.dart';
import '../widgets/tuile_produit.dart';
import '../widgets/choix_type_commande.dart';
import '../widgets/validation_commande_sheet.dart';
import '../widgets/verrou_recuperation.dart';
import '../widgets/vue_mes_taches_serveuse.dart';
import '../widgets/vue_top_suggestions.dart';
import '../../../taches/presentation/taches_providers.dart';
import '../../../defis/domain/defi.dart';
import '../../../defis/presentation/annonces_defis.dart';
import '../../../defis/presentation/chemin_defis.dart';
import '../../../defis/presentation/defis_providers.dart';

/// Interface 1 — Mobile serveuses : prise de commande ultra-rapide.
class PriseCommandePage extends ConsumerStatefulWidget {
  const PriseCommandePage({super.key});

  @override
  ConsumerState<PriseCommandePage> createState() => _PriseCommandePageState();
}

class _PriseCommandePageState extends ConsumerState<PriseCommandePage> {
  int _onglet = 0;
  final _detecteur = DetecteurTransitions();
  bool _suggestionEnCours = false;

  /// Défis réussis dont la fenêtre de victoire est déjà ouverte ou montrée.
  final _victoiresMontrees = <String>{};

  /// Page des défis ouverte à l'entrée dans l'application : une fois par
  /// ouverture (ou connexion), et de nouveau au retour après 15 min ailleurs.
  static final _cheminMontre = <String>{};
  static const _absenceAvantRappel = Duration(minutes: 15);
  bool _cheminOuvert = false;
  DateTime? _quitteLe;
  late final AppLifecycleListener _cycleVie = AppLifecycleListener(
    onHide: () => _quitteLe = DateTime.now(),
    onShow: () {
      final quitte = _quitteLe;
      _quitteLe = null;
      if (quitte == null || DateTime.now().difference(quitte) < _absenceAvantRappel) return;
      _cheminMontre.clear();
      ref.read(mesDefisProvider.notifier).rafraichir();
    },
  );

  @override
  void initState() {
    super.initState();
    _cycleVie; // écoute le passage en arrière-plan
  }

  @override
  void dispose() {
    _cycleVie.dispose();
    _cheminMontre.clear(); // prochaine connexion : la page se rouvre
    super.dispose();
  }

  /// Ouvre la page des défis à l'entrée de la serveuse, avant les victoires.
  Future<void> _ouvrirCheminALEntree(MesDefis defis, String employeId) async {
    if (_cheminOuvert || _cheminMontre.contains(employeId)) return;
    if (!defis.aMontrer(ref.read(maintenantDefisProvider))) return;
    if (commandesARecuperer(ref.read(mesCommandesProvider).valueOrNull ?? const []).isNotEmpty) return;
    _cheminMontre.add(employeId);
    _cheminOuvert = true;
    try {
      await ouvrirCheminDefis(context, onAjouter: _ajouterProduitDefi);
    } finally {
      _cheminOuvert = false;
    }
  }

  /// Menu Top : une seule proposition par commande, au moment où la serveuse
  /// valide (le client a fini de commander). Si le moteur ne répond pas vite,
  /// la validation continue sans popup.
  Future<void> _proposerAvantValidation() async {
    if (!ref.read(suggestionAutoriseeProvider)) return;
    final panier = ref.read(panierProvider);
    if (panier.estVide) return;
    final ids = ref.read(panierProvider.notifier).idsPourSuggestion();
    // Une seule tentative par commande, même si la validation est annulée.
    ref.read(suggestionAutoriseeProvider.notifier).state = false;
    final ResultatMoteurSuggestion resultat;
    try {
      resultat = await ref
          .read(suggestionRepositoryProvider)
          .suggererProduit(ids, commandeId: panier.idCommande)
          .timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('Menu Top à la validation : $e');
      return;
    }
    if (!mounted || resultat.groupeControle) return;
    final s = resultat.suggestion;
    if (s == null || ids.contains(s.produitId)) return;
    if (ref.read(suggestionsRefuseesProvider).contains(s.produitId)) return;
    if ((ref.read(suggestionsVuesCountProvider)[s.produitId] ?? 0) >= 3) return;
    await _afficherSuggestion(s);
  }

  /// Pourboire que rapporteraient ces produits (prix et catégorie du menu,
  /// pour la part restaurant ou bière) à la serveuse connectée.
  int _gainPourboire(Iterable<(int, String?)> produits) {
    final solde = ref.read(pourboireProvider).valueOrNull;
    if (solde == null) return 0;
    return produits.fold(0, (t, p) => t + solde.gainPour(p.$1, activiteId: p.$2));
  }

  /// Catégorie du menu d'un produit du catalogue (null si inconnu).
  String? _activiteDe(String produitId) => (ref.read(produitsProvider).valueOrNull ?? const <Produit>[])
      .where((p) => p.id == produitId)
      .firstOrNull
      ?.activiteId;

  /// Affiche le popup de suggestion plein écran (1 fois par commande, anti-spam).
  Future<void> _afficherSuggestion(SuggestionProduit suggestion) async {
    if (_suggestionEnCours || !mounted) return;
    _suggestionEnCours = true;
    // Bloquer toute nouvelle suggestion pour cette commande.
    ref.read(suggestionAutoriseeProvider.notifier).state = false;
    // Vider le trigger pour annuler d'éventuels calculs concurrents.
    ref.read(suggestionTriggerProvider.notifier).state = const [];
    // Compteur de vues (rotation anti-lassitude : ignoré après 3 vues).
    final countMap = Map<String, int>.from(ref.read(suggestionsVuesCountProvider));
    countMap[suggestion.produitId] = (countMap[suggestion.produitId] ?? 0) + 1;
    ref.read(suggestionsVuesCountProvider.notifier).state = countMap;

    final actions = ref.read(actionsSuggestionProvider);
    final commandeId = ref.read(panierProvider).idCommande;
    final combo = suggestion.combo;
    // « affiche » : base du taux de conversion réel (par paire et créneau).
    actions.enregistrerEvenement(
      type: 'affiche',
      produitId: suggestion.produitId,
      regleId: suggestion.regleId,
      declencheurId: suggestion.declencheurId,
      commandeId: commandeId,
      estCombo: combo != null,
    );

    Produit? produitDuCatalogue(String id) {
      final produits = ref.read(produitsProvider).valueOrNull ?? [];
      final p = produits.where((p) => p.id == id).firstOrNull;
      if (p == null || !p.disponible) return null;
      final qte = ref.read(panierProvider).quantiteDe(p.id);
      if (p.quantiteMax != null && qte >= p.quantiteMax!) return null;
      return p;
    }

    final ajoutes = <String>[];
    final resultat = await afficherPopupSuggestion(
      context,
      suggestion: suggestion,
      gainPourboire: _gainPourboire([(suggestion.prix, suggestion.activiteId)]),
      gainPourboireMenu: _gainPourboire([
        (suggestion.prix, suggestion.activiteId),
        if (combo != null)
          for (final item in combo.items.skip(1)) (item.prix, _activiteDe(item.produitId)),
      ]),
      onAjouter: () {
        final p = produitDuCatalogue(suggestion.produitId);
        if (p != null) {
          ref.read(panierProvider.notifier).ajouterSuggere(p);
          ajoutes.add(p.id);
        }
      },
      onAjouterCombo: combo == null
          ? null
          : () {
              for (final item in combo.items.skip(1)) {
                final p = produitDuCatalogue(item.produitId);
                if (p != null) {
                  ref.read(panierProvider.notifier).ajouterSuggere(p);
                  ajoutes.add(p.id);
                }
              }
            },
    );

    if (!mounted) return;
    _suggestionEnCours = false;

    if (resultat != SuggestionResultat.rien && ajoutes.isNotEmpty) {
      actions.enregistrerEvenement(
        type: 'accepte',
        produitId: suggestion.produitId,
        regleId: suggestion.regleId,
        declencheurId: suggestion.declencheurId,
        commandeId: commandeId,
        estCombo: resultat == SuggestionResultat.duo,
      );
      // Combiné complet : commission combo, due seulement si tous les
      // articles sont encore au panier à l'envoi (prix normal, sans remise).
      final groupe = resultat == SuggestionResultat.duo && ajoutes.length >= 2 ? const Uuid().v4() : null;
      if (groupe != null) {
        ref.read(panierProvider.notifier).ajouterCombo(ComboPanier(groupe: groupe, produitIds: ajoutes));
      }
      for (final id in ajoutes) {
        actions.accepter(SuggestionAcceptee(
          produitId: id,
          regleId: id == suggestion.produitId ? suggestion.regleId : null,
          commissionPercent: groupe == null ? suggestion.commissionPercent : 0,
          commissionMontantFcfa: groupe == null ? suggestion.commissionMontantFcfa : 0,
          declencheurId: suggestion.declencheurId,
          comboGroupe: groupe,
        ));
      }
    } else if (resultat == SuggestionResultat.rien) {
      // Refus : pénalité douce + rotation côté serveur (même contexte).
      actions.enregistrerEvenement(
        type: 'refuse',
        produitId: suggestion.produitId,
        regleId: suggestion.regleId,
        declencheurId: suggestion.declencheurId,
        commandeId: commandeId,
        estCombo: combo != null,
      );
      ref.read(suggestionsRefuseesProvider.notifier).state = {
        ...ref.read(suggestionsRefuseesProvider),
        suggestion.produitId,
      };
    }
  }

  /// Carte des produits en vente. Le provider est gardé en vie par [build]
  /// (`ref.watch(produitsProvider)`), même sur l'onglet Top où la grille n'est
  /// pas affichée ; si la carte est encore en chargement, on l'attend.
  Future<List<Produit>> _carte() async {
    final deja = ref.read(produitsProvider).valueOrNull;
    if (deja != null) return deja;
    try {
      return await ref.read(produitsProvider.future);
    } catch (_) {
      return const [];
    }
  }

  void _messageRapide(String texte) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texte), duration: const Duration(seconds: 3)));
  }

  /// Produit du Top touché : ajouté au panier, ou message clair s'il ne peut pas l'être.
  Future<void> _ajouterProduitTop(String produitId) async {
    final produits = await _carte();
    if (!mounted) return;
    if (produits.isEmpty) {
      _messageRapide('La carte ne se charge pas. Vérifie la connexion puis réessaie.');
      return;
    }
    final p = produits.where((p) => p.id == produitId).firstOrNull;
    if (p == null) {
      _messageRapide("Ce produit n'est plus à la carte.");
      return;
    }
    if (!p.disponible) {
      _messageRapide("${p.nom} est en rupture de stock.");
      return;
    }
    ref.read(panierProvider.notifier).ajouter(p);
    _messageRapide('${p.nom} ajouté au panier');
    setState(() => _onglet = 0);
  }

  /// Menu du moment accepté depuis l'écran Top : plat + accompagnements au
  /// panier ; les accompagnements comptent comme ventes suggérées (commission
  /// recalculée et sécurisée côté serveur, au prix normal).
  Future<void> _ajouterMenuDuMoment(MenuDuMoment menu) async {
    final produits = await _carte();
    if (!mounted) return;
    if (produits.isEmpty) {
      _messageRapide('La carte ne se charge pas. Vérifie la connexion puis réessaie.');
      return;
    }
    final panier = ref.read(panierProvider.notifier);
    Produit? dispo(String id) {
      final p = produits.where((p) => p.id == id).firstOrNull;
      if (p == null || !p.disponible) return null;
      final qte = ref.read(panierProvider).quantiteDe(p.id);
      if (p.quantiteMax != null && qte >= p.quantiteMax!) return null;
      return p;
    }

    final plat = dispo(menu.plat.produitId);
    if (plat == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('${menu.plat.nom} n\'est plus disponible')));
      return;
    }
    panier.ajouter(plat);
    final ajoutes = <String>[];
    for (final item in menu.items) {
      final p = dispo(item.produitId);
      if (p != null) {
        panier.ajouterSuggere(p);
        ajoutes.add(p.id);
      }
    }
    // L'ajout du plat a pu déclencher le moteur : le menu en tient lieu.
    ref.read(suggestionAutoriseeProvider.notifier).state = false;
    ref.read(suggestionTriggerProvider.notifier).state = const [];

    if (ajoutes.isNotEmpty) {
      final actions = ref.read(actionsSuggestionProvider);
      final commandeId = ref.read(panierProvider).idCommande;
      actions.enregistrerEvenement(
        type: 'accepte',
        produitId: ajoutes.first,
        declencheurId: plat.id,
        commandeId: commandeId,
        estCombo: true,
      );
      // Même un seul ajout (plat + bière, plat + glace...) compte comme
      // menu : la commission combo affichée sur la carte est bien versée.
      final groupe = const Uuid().v4();
      panier.ajouterCombo(ComboPanier(groupe: groupe, produitIds: ajoutes));
      for (final id in ajoutes) {
        actions.accepter(SuggestionAcceptee(
          produitId: id,
          commissionPercent: 0,
          commissionMontantFcfa: 0,
          declencheurId: plat.id,
          comboGroupe: groupe,
        ));
      }
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Menu ajouté : ${1 + ajoutes.length} article${ajoutes.isEmpty ? '' : 's'}'),
        duration: const Duration(seconds: 2),
      ));
    setState(() => _onglet = 0);
  }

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
        couleur: CouleursDefis.enCoursFonce,
        message: enPreparation.length == 1
            ? '${enPreparation.single.libelleNumero} en préparation'
            : '${enPreparation.length} commandes en préparation',
      );
    }
  }

  /// Petit message de félicitations en bas de l'écran (un après l'autre).
  /// Défis : fenêtre de victoire pour chaque gain pas encore collecté, puis
  /// rappels (nouveau défi, « plus que 3 », dernières minutes).
  void _suivreDefis(MesDefis? defis) {
    final s = ref.read(sessionControllerProvider).valueOrNull;
    if (defis == null || !defis.eligible || s is! EmployeConnecte) return;
    final employeId = s.employe.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ouvrirCheminALEntree(defis, employeId);
      _montrerVictoires(defis.aCollecter);
    });
    ref
        .read(annoncesDefisProvider)
        .aAfficher(defis, employeId: s.employe.id, maintenant: ref.read(maintenantDefisProvider))
        .then(_afficherAnnoncesDefis)
        .catchError((Object e) => debugPrint('annonces défis : $e'));
  }

  Future<void> _montrerVictoires(List<Defi> gagnes) async {
    for (final d in gagnes) {
      if (!mounted || !_victoiresMontrees.add(d.id)) continue;
      ref.read(alertesSonoresProvider).bip();
      await afficherDefiReussi(context, d);
      if (!mounted) return;
      await ref.read(mesDefisProvider.notifier).collecter(d.id);
    }
  }

  /// Bouton « + produit » de la carte Défi du moment : ajoute à la commande
  /// en cours et revient sur l'onglet Commande.
  void _ajouterProduitDefi(String produitId) {
    if (!mounted) return;
    final produits = ref.read(produitsProvider).valueOrNull ?? const <Produit>[];
    final p = produits.where((p) => p.id == produitId).firstOrNull;
    final messager = ScaffoldMessenger.of(context);
    if (p == null || !p.disponible) {
      messager.showSnackBar(const SnackBar(content: Text("Ce produit n'est pas disponible en ce moment.")));
      return;
    }
    final qte = ref.read(panierProvider).quantiteDe(p.id);
    if (p.quantiteMax != null && qte >= p.quantiteMax!) {
      messager.showSnackBar(SnackBar(content: Text('Plus de ${p.nom} disponible.')));
      return;
    }
    ref.read(panierProvider.notifier).ajouter(p);
    setState(() => _onglet = 0);
    messager.hideCurrentSnackBar();
    messager.showSnackBar(SnackBar(
      duration: const Duration(seconds: 2),
      content: Text('${p.nom} ajouté à la commande'),
    ));
  }

  void _afficherAnnoncesDefis(List<AnnonceDefi> annonces) {
    if (!mounted || annonces.isEmpty) return;
    final a = annonces.last;
    if (a.type != TypeAnnonceDefi.nouveau) HapticFeedback.mediumImpact();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 6),
      backgroundColor: a.type == TypeAnnonceDefi.pris ? const Color(0xFF475569) : CouleursDefis.enCoursFonce,
      action: SnackBarAction(
        label: 'Voir',
        textColor: Colors.white,
        onPressed: () => ouvrirCheminDefis(context, onAjouter: _ajouterProduitDefi),
      ),
      content: Row(
        children: [
          Icon(
            a.type == TypeAnnonceDefi.pris ? Icons.emoji_events_rounded : Icons.local_fire_department_rounded,
            color: Colors.white,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.titre, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(a.texte, style: const TextStyle(color: Colors.white)),
              ],
            ),
          ),
        ],
      ),
    ));
  }

  void _afficherAnnonces(List<AnnoncePourboire> annonces) {
    if (!mounted) return;
    final messager = ScaffoldMessenger.of(context);
    for (final a in annonces) {
      messager.showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        backgroundColor: const Color(0xFF6D28D9),
        content: Row(
          children: [
            const Icon(Icons.celebration_rounded, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.titre,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(a.texte, style: const TextStyle(color: Colors.white)),
                ],
              ),
            ),
          ],
        ),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Surveillé ici pour que le panier survive au changement d'onglet.
    final nbArticles = ref.watch(panierProvider.select((p) => p.nbArticles));
    // Garder ces providers en vie le temps de la commande (autoDispose).
    ref.watch(suggestionsAccepteesProvider);
    ref.watch(suggestionAutoriseeProvider);
    ref.watch(suggestionsVuesCountProvider);
    // Temps réel + compteur : actifs sur les deux onglets.
    ref.watch(synchroServeuseProvider);
    // Carte gardée en vie sur tous les onglets : sans cela, sur l'onglet Top
    // (grille non affichée) le provider autoDispose était libéré et la carte
    // lue vide, d'où « ... n'est plus disponible » et des clics sans effet.
    ref.watch(produitsProvider);
    final mesCommandes = ref.watch(mesCommandesProvider).valueOrNull ?? const <CommandeResume>[];
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final role = session is EmployeConnecte ? session.employe.role : null;
    final nbTachesEnAttente =
        ref.watch(tachesServeuseProvider).valueOrNull?.length ?? 0;
    ref.listen(mesCommandesProvider, (_, suivant) {
      final liste = suivant.valueOrNull;
      if (liste == null) return;
      _alerter(_detecteur.analyser([
        for (final c in liste) EtatCommande(c.id, c.numero, c.type, c.statut),
      ]));
    });

    // Messages d'encouragement : palier des produits du jour et caps de
    // ventes, une fois par palier et par jour (mémorisé sur l'appareil).
    ref.listen(pourboireProvider, (_, suivant) {
      final p = suivant.valueOrNull;
      final s = ref.read(sessionControllerProvider).valueOrNull;
      if (p == null || s is! EmployeConnecte) return;
      ref
          .read(annoncesPourboireProvider)
          .aAfficher(p, employeId: s.employe.id)
          .then(_afficherAnnonces)
          .catchError((Object e) => debugPrint('annonces pourboire : $e'));
    });

    // Défis à bonus : chemin, rappels et coffre à collecter.
    ref.listen(mesDefisProvider, (_, suivant) => _suivreDefis(suivant.valueOrNull));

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
        titre: switch (_onglet) {
          0 => switch (role) {
                RoleEmploye.serveuse => session is EmployeConnecte ? session.restaurant.nom : 'Nouvelle commande',
                RoleEmploye.brochettier => 'Vente Brochettes',
                _ => 'Vente au comptoir',
              },
          1 => 'Mes commandes',
          _ => 'Top recommandations',
        },
        actions: [
          const BoutonModeAffichage(),
          const BoutonWallet(),
          Badge.count(
            count: nbTachesEnAttente,
            isLabelVisible: nbTachesEnAttente > 0,
            child: IconButton(
              tooltip: 'Mes tâches',
              icon: const Icon(Icons.assignment_outlined),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                builder: (_) => const MesTachesSheet(),
              ),
            ),
          ),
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
            if (_onglet != 2)
              BandeauMesVentes(onTap: _onglet == 0 ? () => setState(() => _onglet = 1) : null),
            BandeauDefis(onAjouter: _ajouterProduitDefi),
            Expanded(
              child: switch (_onglet) {
                0 => _PanneauCommande(avantValidation: _proposerAvantValidation),
                1 => const MesCommandesVue(),
                _ => VueTopSuggestions(
                    onAjouter: _ajouterProduitTop,
                    onProposerMenu: _ajouterMenuDuMoment,
                  ),
              },
            ),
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
              const NavigationDestination(
                icon: Icon(Icons.emoji_events_outlined),
                selectedIcon: _IconeActive(Icons.emoji_events),
                label: 'Top',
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
  const _PanneauCommande({required this.avantValidation});

  /// Menu Top proposé juste avant le choix Sur place / À emporter.
  final Future<void> Function() avantValidation;

  @override
  ConsumerState<_PanneauCommande> createState() => _PanneauCommandeState();
}

class _PanneauCommandeState extends ConsumerState<_PanneauCommande> {
  String? _activiteId; // null = toutes

  /// « Valider » : 1) choix Sur place / À emporter,
  /// 2) résumé + encaissement direct ou envoi en cuisine.
  Future<void> _valider() async {
    final messager = ScaffoldMessenger.of(context);
    final session = ref.read(sessionControllerProvider).valueOrNull;

    await widget.avantValidation();
    if (!mounted || ref.read(panierProvider).estVide) return;

    final type = await choisirTypeCommande(context);
    if (type == null || !mounted) return;
    ref.read(panierProvider.notifier).changerType(type);

    final panierDirect = ref.read(panierProvider).venteDirecte;
    final creee = await showModalBottomSheet<CommandeCreee>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const ValidationCommandeSheet(),
    );
    if (creee == null) return;
    final venteDirecte = panierDirect ||
        (session is EmployeConnecte && session.employe.role == RoleEmploye.brochettier);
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

    final grille = produits.when(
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
    );

    return LayoutBuilder(
      builder: (context, contraintes) {
        // ── Grand écran : grille + panneau panier côte à côte ──────────────
        if (contraintes.maxWidth >= 700) {
          return Row(
            children: [
              Expanded(child: grille),
              const VerticalDivider(width: 1),
              SizedBox(
                width: 310,
                child: _PanelPanierVivant(onValider: _valider),
              ),
            ],
          );
        }
        // ── Mobile : barre flottante en bas ────────────────────────────────
        return Stack(
          children: [
            Positioned.fill(child: grille),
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
      },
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

  // ── Douchette / scanner de codes-barres ──────────────────────────────────
  String _barcodeBuffer = '';
  int _derniereTouche = 0;
  bool _pageArticleOuverte = false; // true pendant l'ouverture de PageArticle (création)

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_gererTouche);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_gererTouche);
    _recherche.dispose();
    super.dispose();
  }

  bool _gererTouche(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    // PageArticle ouverte en plein écran : ne pas interférer.
    if (_pageArticleOuverte) return false;

    final maintenant = DateTime.now().millisecondsSinceEpoch;
    final intervalle = maintenant - _derniereTouche;
    _derniereTouche = maintenant;

    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final code = _barcodeBuffer;
      _barcodeBuffer = '';

      if (code.length > 3 && mounted) {
        if (_recherche.text.isNotEmpty) _recherche.clear();
        _traiterScan(code);
      }
      // Toujours consommer Enter : empêche la navigation navigateur (PWA).
      return true;
    }

    // Réinitialiser le buffer si l'intervalle est trop long (saisie humaine lente).
    if (intervalle > 80) _barcodeBuffer = '';

    final char = event.character;
    if (char == null || char.isEmpty) return false;

    _barcodeBuffer += char;
    // Caractères de contrôle ASCII (LF, CR…) : toujours consommer pour bloquer
    // les raccourcis navigateur (ex. LF = Ctrl+J → Chrome Téléchargements).
    if (char.codeUnits.first < 0x20) return true;
    // Consommer les caractères rapides (cadence scanner).
    // Le premier caractère (intervalle long) est laissé passer pour
    // ne pas bloquer la saisie manuelle normale.
    return intervalle <= 80;
  }

  void _traiterScan(String code) {
    if (!mounted) return;
    final produits = ref.read(produitsProvider).valueOrNull;
    if (produits == null) return;

    // Supprimer les caractères de contrôle ASCII (LF, CR…) qu'un scanner peut
    // envoyer comme terminateurs, puis normaliser les espaces.
    final codeNorm = code.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
    if (codeNorm.isEmpty) return;

    final produit = produits
        .where((p) => p.codeBarre != null && p.codeBarre == codeNorm)
        .firstOrNull;

    if (produit != null) {
      // Ajout direct au panier — aucune popup, quelque soit la taille d'écran.
      final qte = ref.read(panierProvider).quantiteDe(produit.id);
      final maxAtteint = produit.quantiteMax != null && qte >= produit.quantiteMax!;
      if (produit.disponible && !maxAtteint) {
        HapticFeedback.selectionClick();
        ref.read(panierProvider.notifier).ajouter(produit);
      }
      return;
    }

    // Produit inconnu : SnackBar pour tous ; manager/admin ont un bouton "Créer".
    final session = ref.read(sessionControllerProvider).valueOrNull;
    final role = session is EmployeConnecte ? session.employe.role : null;
    final peutCreer = role == RoleEmploye.manager || role == RoleEmploye.admin;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Code « $codeNorm » inconnu dans la carte'),
        action: peutCreer
            ? SnackBarAction(
                label: 'Créer',
                onPressed: () => _ouvrirCreationRapide(codeNorm),
              )
            : null,
      ));
  }

  Future<void> _ouvrirCreationRapide(String codeBarre) async {
    List<ActiviteCatalogue> activites;
    try {
      activites = await ref.read(catalogueProvider.future);
    } catch (_) {
      activites = const [];
    }
    if (!mounted) return;
    if (activites.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Code « $codeBarre » inconnu dans la carte')),
      );
      return;
    }
    _pageArticleOuverte = true;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PageArticle(
        article: ArticleCatalogue(
          activiteId: activites.first.id,
          nom: '',
          prix: 0,
          codeBarre: codeBarre,
        ),
        activites: activites,
      ),
    ));
    _pageArticleOuverte = false;
    // Rafraîchir la carte après une éventuelle création.
    ref.invalidate(produitsProvider);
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
            onSubmitted: (_) {}, // Empêche la soumission de formulaire HTML (PWA).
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
                    return PastilleDefi(
                      produitId: p.id,
                      child: TuileProduit(
                        produit: p,
                        quantite: panier.quantiteDe(p.id),
                        onAjouter: () => ctrl.ajouter(p),
                        onRetirer: () => ctrl.retirer(p.id),
                      ),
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

// ─────────────────────────────────────────────────────────────────────────────
// Panneau panier vivant (droite, grand écran)
// ─────────────────────────────────────────────────────────────────────────────

class _PanelPanierVivant extends ConsumerStatefulWidget {
  const _PanelPanierVivant({required this.onValider});
  final VoidCallback onValider;

  @override
  ConsumerState<_PanelPanierVivant> createState() => _PanelPanierVivantState();
}

class _PanelPanierVivantState extends ConsumerState<_PanelPanierVivant> {
  // IDs récemment scannés → flash ambré
  final _recents = <String>{};

  void _flash(String produitId) {
    setState(() => _recents.add(produitId));
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _recents.remove(produitId));
    });
  }

  @override
  Widget build(BuildContext context) {
    final panier = ref.watch(panierProvider);
    final ctrl = ref.read(panierProvider.notifier);
    final couleurs = Theme.of(context).colorScheme;

    ref.listen(panierProvider, (prev, next) {
      if (prev == null) return;
      for (final ligne in next.lignes) {
        if (ligne.quantite > prev.quantiteDe(ligne.produit.id)) {
          _flash(ligne.produit.id);
        }
      }
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── En-tête ──────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
          child: Row(
            children: [
              Icon(Icons.receipt_long_outlined, size: 20, color: couleurs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    key: ValueKey(panier.nbArticles),
                    panier.estVide
                        ? 'Commande en cours'
                        : '${panier.nbArticles} article${panier.nbArticles > 1 ? 's' : ''}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: couleurs.onSurface,
                    ),
                  ),
                ),
              ),
              if (!panier.estVide)
                TextButton(
                  onPressed: ctrl.vider,
                  style: TextButton.styleFrom(
                    foregroundColor: couleurs.error,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: const Text('Vider'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),

        // ── Liste des articles ────────────────────────────────────────────
        Expanded(
          child: panier.estVide
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.qr_code_scanner,
                          size: 52, color: couleurs.outlineVariant),
                      const SizedBox(height: 14),
                      Text(
                        'Scannez un article\nou touchez la grille',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: couleurs.onSurfaceVariant, fontSize: 14),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: panier.lignes.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: couleurs.outlineVariant.withValues(alpha: 0.4)),
                  itemBuilder: (_, i) {
                    final ligne = panier.lignes[i];
                    return _LignePanierPanel(
                      key: ValueKey(ligne.produit.id),
                      ligne: ligne,
                      flash: _recents.contains(ligne.produit.id),
                      onAjouter: () => ctrl.ajouter(ligne.produit),
                      onRetirer: () => ctrl.retirer(ligne.produit.id),
                    );
                  },
                ),
        ),

        const Divider(height: 1),

        // ── Total + Valider ───────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Total',
                      style: TextStyle(
                          fontSize: 13, color: couleurs.onSurfaceVariant)),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween(
                                begin: const Offset(0, 0.4), end: Offset.zero)
                            .animate(anim),
                        child: child,
                      ),
                    ),
                    child: Text(
                      Fcfa.formater(panier.total),
                      key: ValueKey(panier.total),
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: Neutres.ambreFonce,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: couleurs.surfaceContainer,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                onPressed: panier.estVide ? null : widget.onValider,
                icon: const Icon(Icons.check_rounded),
                label: const Text('Valider la commande'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _LignePanierPanel extends StatefulWidget {
  const _LignePanierPanel({
    super.key,
    required this.ligne,
    required this.flash,
    required this.onAjouter,
    required this.onRetirer,
  });

  final LignePanier ligne;
  final bool flash;
  final VoidCallback onAjouter;
  final VoidCallback onRetirer;

  @override
  State<_LignePanierPanel> createState() => _LignePanierPanelState();
}

class _LignePanierPanelState extends State<_LignePanierPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _alpha;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 750));
    _alpha = Tween(begin: 0.28, end: 0.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }

  @override
  void didUpdateWidget(_LignePanierPanel old) {
    super.didUpdateWidget(old);
    if (widget.flash && !old.flash) _ctrl.forward(from: 0.0);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) => ColoredBox(
        color: Neutres.ambre.withValues(alpha: _alpha.value),
        child: child,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            // Quantité avec animation scale
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: Container(
                key: ValueKey(widget.ligne.quantite),
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Neutres.ambreFonce,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  '${widget.ligne.quantite}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Nom + prix unitaire
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.ligne.produit.nom,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: couleurs.onSurface,
                    ),
                  ),
                  Text(
                    Fcfa.formater(widget.ligne.produit.prix),
                    style: TextStyle(
                        fontSize: 11, color: couleurs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            // Sous-total
            Text(
              Fcfa.formater(widget.ligne.sousTotal),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: couleurs.onSurface,
              ),
            ),
            const SizedBox(width: 4),
            // − / +
            _MiniIconBtn(
              icone: widget.ligne.quantite == 1
                  ? Icons.delete_outline
                  : Icons.remove,
              onPressed: widget.onRetirer,
              couleur: widget.ligne.quantite == 1 ? couleurs.error : null,
            ),
            _MiniIconBtn(icone: Icons.add, onPressed: widget.onAjouter),
          ],
        ),
      ),
    );
  }
}

class _MiniIconBtn extends StatelessWidget {
  const _MiniIconBtn(
      {required this.icone, required this.onPressed, this.couleur});

  final IconData icone;
  final VoidCallback onPressed;
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 32,
      child: IconButton(
        padding: EdgeInsets.zero,
        icon: Icon(icone, size: 17),
        style: IconButton.styleFrom(
          foregroundColor:
              couleur ?? Theme.of(context).colorScheme.onSurface,
        ),
        onPressed: onPressed,
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/providers.dart';
import '../../../../shared/domain/statut_commande.dart';
import '../../../../core/notifications/alertes_sonores.dart';
import '../../../../core/printing/imprimante_config.dart';
import '../../../../core/printing/selecteur_imprimante.dart';
import '../../../../core/printing/ticket_printer.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../core/router/app_router.dart';
import '../../../../shared/domain/alertes_commandes.dart';
import '../../../../shared/domain/remise_caisse_statut.dart';
import '../../../../shared/domain/type_commande.dart';
import '../../domain/entities/manager_entities.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/mode_affichage.dart';
import '../../../../features/auth/presentation/controllers/session_controller.dart';
import '../../../../shared/widgets/confirmation_sortie.dart';
import '../../../../shared/widgets/ecran_module.dart';
import '../controllers/manager_providers.dart';
import '../widgets/dialogue_remise_caisse.dart';
import '../widgets/vue_achats.dart';
import '../widgets/vue_alertes.dart';
import '../widgets/vue_caisses.dart';
import '../widgets/vue_charges_fixes.dart';
import '../widgets/vue_analyses.dart';
import '../widgets/vue_benefices.dart';
import '../widgets/vue_catalogue.dart';
import '../widgets/vue_commandes.dart';
import '../widgets/vue_personnel.dart';
import '../widgets/vue_rapport.dart';
import '../widgets/vue_suivi_remises.dart';
import '../widgets/vue_tableau_bord.dart';
import '../widgets/verrou_commande_prete_manager.dart';
import '../widgets/vue_impressions.dart';
import '../widgets/vue_taches.dart';
import '../widgets/vue_tendances.dart';
import '../widgets/vue_suggestions.dart';
import '../widgets/vue_paie_serveuses.dart';
import '../widgets/vue_pourboires.dart';
import '../widgets/vue_ventes.dart';
import '../../../stock_cuisine/presentation/vue_stock_cuisine.dart';

const _sections = [
  (Icons.dashboard_outlined, Icons.dashboard, 'Tableau de bord'),        // 0
  (Icons.receipt_long_outlined, Icons.receipt_long, 'Commandes'),        // 1
  (Icons.point_of_sale_outlined, Icons.point_of_sale, 'Caisses'),        // 2
  (Icons.menu_book_outlined, Icons.menu_book, 'Catalogue'),              // 3
  (Icons.manage_accounts_outlined, Icons.manage_accounts, 'Utilisateurs'), // 4
  (Icons.insights_outlined, Icons.insights, 'Analyses'),                  // 5
  (Icons.trending_up_outlined, Icons.trending_up, 'Bénéfices & Marges'), // 6
  (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Charges fixes'), // 7
  (Icons.shopping_cart_outlined, Icons.shopping_cart, 'Achats'),          // 8
  (Icons.show_chart_outlined, Icons.show_chart, 'Tendances 30j'),         // 9
  (Icons.summarize_outlined, Icons.summarize, 'Rapport mensuel'),         // 10
  (Icons.notifications_outlined, Icons.notifications, 'Alertes'),         // 11
  (Icons.assignment_outlined, Icons.assignment, 'Tâches d\'équipe'),       // 12
  (Icons.print_outlined, Icons.print, 'Impressions'),                      // 13
  (Icons.savings_outlined, Icons.savings, 'Remises caisse'),              // 14
  (Icons.storefront_outlined, Icons.storefront, 'Ventes'),               // 15
  (Icons.psychology_outlined, Icons.psychology, 'Suggestions'),          // 16
  (Icons.volunteer_activism_outlined, Icons.volunteer_activism, 'Pourboires'), // 17
  (Icons.payments_outlined, Icons.payments, 'Paie serveuses'),           // 18
  (Icons.inventory_2_outlined, Icons.inventory_2, 'Stocks cuisine'),     // 19
];

/// Interface 3 — Web manager : tableau de bord, commandes, caisses.
class TableauBordManagerPage extends ConsumerStatefulWidget {
  const TableauBordManagerPage({super.key, this.sectionInitiale = 0});

  final int sectionInitiale;

  static const sectionUtilisateurs = 4;
  static const sectionAnalyses = 5;
  static const sectionSuggestions = 16;
  static const sectionPaie = 18;
  static const sectionStockCuisine = 19;

  @override
  ConsumerState<TableauBordManagerPage> createState() => _TableauBordManagerPageState();
}

class _TableauBordManagerPageState extends ConsumerState<TableauBordManagerPage> {
  late int _section;
  final _detecteur = DetecteurTransitions();
  final _commandesVues = <String>{};
  bool _premiereCharge = true;
  final _pretesNotifiees = <String>{};
  final _pretesEnAttente = <CommandeManager>[];
  final _ventesNotifiees = <String>{};
  bool _premiereNotifVente = true;
  bool _premiereRemise = true;
  final _remisesNotifiees = <String>{};
  final _remisesEnAttente = <CommandeManager>[];

  /// Rappel périodique toutes les 2 min pour les plats prêts non retirés.
  Timer? _timerRappelRetrait;

  @override
  void didUpdateWidget(TableauBordManagerPage ancien) {
    super.didUpdateWidget(ancien);
    // Lien interne (?section=...) alors que la page est déjà ouverte.
    if (widget.sectionInitiale != ancien.sectionInitiale) _section = widget.sectionInitiale;
  }

  @override
  void initState() {
    super.initState();
    _section = widget.sectionInitiale;
    // Demande la permission de notifications OS (dialog unique du navigateur).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(alertesSonoresProvider).demanderPermissionNotifications();
    });
    // Rappel toutes les 2 min pour les plats prêts non retirés.
    _timerRappelRetrait = Timer.periodic(
      const Duration(minutes: 2),
      (_) => _rappelRetrait(),
    );
  }

  @override
  void dispose() {
    _timerRappelRetrait?.cancel();
    super.dispose();
  }

  String get _nomEtablissement {
    final etat = ref.read(sessionControllerProvider).valueOrNull;
    return etat is EmployeConnecte ? etat.restaurant.nom : 'BIK Resto';
  }

  void _afficherPalier(int montant) {
    HapticFeedback.heavyImpact();
    ref.read(alertesSonoresProvider).bip();
    showDialog<void>(
      context: context,
      builder: (_) => _DialogPalierCA(montant: montant),
    );
  }

  void _alerter(List<AlerteCommande> alertes) {
    final pretes = alertes.where((a) => a.alerte == TypeAlerte.prete).toList();
    if (pretes.isEmpty || !mounted) return;
    final sons = ref.read(alertesSonoresProvider);
    sons.sonnerie();
    sons.vibrer();
    final toutesCommandes =
        ref.read(commandesManagerProvider).valueOrNull ?? [];
    final nouvelles = <CommandeManager>[];
    for (final a in pretes) {
      if (!_pretesNotifiees.add(a.id)) continue;
      final cmd = toutesCommandes.where((c) => c.id == a.id).firstOrNull;
      if (cmd != null) nouvelles.add(cmd);
    }
    if (nouvelles.isNotEmpty) setState(() => _pretesEnAttente.addAll(nouvelles));
  }

  /// Rappel périodique : alerte sonore + SnackBar pour chaque commande prête
  /// non encore retirée. Se déclenche toutes les 2 min via [_timerRappelRetrait].
  void _rappelRetrait() {
    if (!mounted) return;
    final commandes = ref.read(commandesManagerProvider).valueOrNull ?? [];
    final pretes = commandes.where((c) => c.statut == StatutCommande.prete && !c.annulee).toList();
    if (pretes.isEmpty) return;

    final sons = ref.read(alertesSonoresProvider);
    sons.bip();

    final noms = pretes
        .map((c) => c.numero != null ? '#${c.numero}' : 'Commande')
        .join(' · ');

    final minutesMax = pretes
        .where((c) => c.preteLe != null)
        .map((c) => DateTime.now().difference(c.preteLe!).inMinutes)
        .fold<int>(0, (a, b) => a > b ? a : b);

    final couleur = minutesMax >= 4 ? Neon.crimson : Neon.ambre;

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 12),
      backgroundColor: Color.alphaBlend(couleur.withValues(alpha: 0.15), Neon.carte),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: couleur, width: 1),
      ),
      content: Row(
        children: [
          Icon(Icons.room_service, color: couleur, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${pretes.length} plat${pretes.length > 1 ? 's' : ''} à retirer',
                  style: TextStyle(color: Neon.texte, fontWeight: FontWeight.w700, fontSize: 14),
                ),
                Text(
                  noms,
                  style: TextStyle(color: couleur, fontWeight: FontWeight.w600, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
      action: SnackBarAction(
        label: 'Voir',
        textColor: couleur,
        onPressed: () => setState(() => _section = 1),
      ),
    ));
  }

  void _notifierNouvellesVentes(List<CommandeManager> commandes) {
    if (_premiereNotifVente) {
      _premiereNotifVente = false;
      for (final c in commandes) {
        _ventesNotifiees.add(c.id);
      }
      return;
    }
    if (!mounted) return;
    for (final c in commandes) {
      if (_ventesNotifiees.add(c.id) && !c.annulee) {
        _afficherNotifNouvelleVente(c);
      }
    }
  }

  void _detecterRemisesEnAttente(List<CommandeManager> commandes) {
    if (_premiereRemise) {
      _premiereRemise = false;
      for (final c in commandes) {
        if (c.remiseCaisseStatut == RemiseCaisseStatut.enAttente) {
          _remisesNotifiees.add(c.id);
        }
      }
      return;
    }
    if (!mounted) return;
    // Nettoyer les IDs qui ne sont plus en_attente (validés ou refusés)
    // pour permettre une nouvelle notification si la serveuse renvoie.
    final enAttenteIds = {
      for (final c in commandes)
        if (c.remiseCaisseStatut == RemiseCaisseStatut.enAttente) c.id,
    };
    _remisesNotifiees.removeWhere((id) => !enAttenteIds.contains(id));
    // Déclencher une popup pour chaque nouvelle remise en attente.
    for (final c in commandes) {
      if (c.remiseCaisseStatut == RemiseCaisseStatut.enAttente &&
          _remisesNotifiees.add(c.id)) {
        setState(() => _remisesEnAttente.add(c));
      }
    }
  }

  void _afficherNotifNouvelleVente(CommandeManager c) {
    final sons = ref.read(alertesSonoresProvider);
    sons.bip();
    final table = c.numTable?.trim() ?? '';
    final lieu = c.type == TypeCommande.surPlace
        ? (table.isEmpty ? 'Sur place' : 'Table $table')
        : 'À emporter';
    sons.notifier(
      titre: '🧾 Nouvelle commande${c.numero != null ? ' n°${c.numero}' : ''}',
      corps: lieu,
    );
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 6),
      backgroundColor: const Color(0xFF0F2A1A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Neon.emeraude, width: 1),
      ),
      content: Row(
        children: [
          const Icon(Icons.receipt_long, color: Neon.emeraude, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${c.serveuse ?? 'Serveuse'} · $lieu',
                  style: TextStyle(
                    color: Neon.texte,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                Text(
                  Fcfa.formater(c.total),
                  style: const TextStyle(
                    color: Neon.emeraude,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ));
  }

  void _impresisonAuto(List<CommandeManager> commandes) {
    final estPremiere = _premiereCharge;
    _premiereCharge = false;

    final historique = ref.read(impressionHistoriqueProvider.notifier);
    if (!ref.read(autoImpressionProvider)) return;

    for (final c in commandes) {
      // _commandesVues.add retourne true seulement si c.id était absent
      if (_commandesVues.add(c.id)) {
        // Priorité au flag serveur ; fallback sur historique local
        final dejaImprime = c.dejaImprime || historique.estImprime(c.id);
        if (!estPremiere && !dejaImprime) {
          _imprimerTicket(c);
        }
      }
    }
  }

  void _imprimerTicket(CommandeManager c) {
    _doTicket(c).catchError((Object e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impression échouée — commande #${c.numero ?? '–'} ($e)'),
          action: SnackBarAction(
            label: 'Réimprimer',
            onPressed: () => _imprimerTicket(c),
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
          duration: const Duration(seconds: 10),
        ),
      );
    });
  }

  Future<void> _doTicket(CommandeManager c) async {
    final imprimante = ref.read(imprimanteProvider);
    final lignes = [
      for (final l in c.lignes)
        (produit: l.produit, quantite: l.quantite, prixUnitaire: l.prixUnitaire),
    ];
    await TicketPrinter.imprimerTicketCaisseManager(
      imprimante: imprimante,
      nomEtablissement: _nomEtablissement,
      numeroCommande: '${c.numero ?? c.id.substring(0, 8)}',
      lignes: lignes,
      total: c.total,
      modePaiement: c.modePaiement?.code ?? 'en_attente',
      date: c.encaisseLe ?? c.creeLe,
    );

    // Double garantie anti-doublon : serveur (idempotent) + local
    ref.read(impressionHistoriqueProvider.notifier).marquerImprime(c.id);
    ref.read(managerRepositoryProvider).marquerImprimee(c.id).ignore();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Commande #${c.numero ?? '–'} → '
          '${imprimante == null ? 'Sélectionner une imprimante (⚙ icône impression)' : 'ticket imprimé'}',
        ),
        action: SnackBarAction(
          label: 'Réimprimer',
          onPressed: () => _doTicket(c),
        ),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  /// Impression manuelle depuis le détail d'une commande (bouton Réimprimer).
  void imprimerCommandeManuelle(CommandeManager c) => _imprimerTicket(c);

  @override
  Widget build(BuildContext context) {
    ref.watch(synchroManagerProvider);
    ref.watch(commandesManagerProvider);
    ref.listen(tableauBordProvider, (_, suivant) {
      final tb = suivant.valueOrNull;
      if (tb == null || !mounted) return;
      final nouveaux = ref.read(paliersNotifiesProvider.notifier).verifier(tb.caEncaisse);
      if (nouveaux.isEmpty) return;
      _afficherPalier(nouveaux.last);
    });
    ref.listen(commandesManagerProvider, (_, suivant) {
      final liste = suivant.valueOrNull;
      if (liste == null) return;
      _alerter(_detecteur.analyser([
        for (final c in liste) EtatCommande(c.id, c.numero, c.type, c.statut),
      ]));
      _impresisonAuto(liste);
      _notifierNouvellesVentes(liste);
      _detecterRemisesEnAttente(liste);
    });

    final connecte = ref.watch(tempsReelManagerProvider);
    final aEncaisser = ref.watch(tableauBordProvider).valueOrNull?.nbAEncaisser ?? 0;
    final nbImpressions = ref.watch(nbCommandesJourProvider);
    final nbRemisesEnAttente = ref.watch(commandesManagerProvider).valueOrNull
            ?.where((c) => c.remiseCaisseStatut == RemiseCaisseStatut.enAttente)
            .length ??
        0;
    final large = MediaQuery.sizeOf(context).width >= 900;

    final sectionSafe = _section.clamp(0, _sections.length - 1);

    Widget icone(int i, {required bool active}) {
      final icon = Icon(active ? _sections[i].$2 : _sections[i].$1);
      if (i == 1 && aEncaisser > 0) {
        return Badge(label: Text('$aEncaisser'), child: icon);
      }
      if (i == 13 && nbImpressions > 0) {
        return Badge(label: Text('$nbImpressions'), child: icon);
      }
      if (i == 14 && nbRemisesEnAttente > 0) {
        return Badge(label: Text('$nbRemisesEnAttente'), child: icon);
      }
      return icon;
    }

    void ouvrirPlus() {
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 16, 4),
                  child: Text('ANALYSE & FINANCE',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                          color: Neon.gris)),
                ),
                for (final i in [5, 6, 8, 9, 10, 15])
                  ListTile(
                    leading: Icon(sectionSafe == i ? _sections[i].$2 : _sections[i].$1),
                    title: Text(_sections[i].$3),
                    selected: sectionSafe == i,
                    onTap: () {
                      Navigator.pop(context);
                      setState(() => _section = i);
                    },
                  ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
                  child: Text('GESTION',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                          color: Neon.gris)),
                ),
                for (final i in [4, 7, 11, 12, 13, 14, 16])
                  ListTile(
                    leading: Badge(
                      isLabelVisible: i == 14 && nbRemisesEnAttente > 0,
                      label: Text('$nbRemisesEnAttente'),
                      child: Icon(sectionSafe == i ? _sections[i].$2 : _sections[i].$1),
                    ),
                    title: Text(_sections[i].$3),
                    selected: sectionSafe == i,
                    onTap: () {
                      Navigator.pop(context);
                      setState(() => _section = i);
                    },
                  ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
                  child: Text('APPARENCE',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                          color: Neon.gris)),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: SelecteurModeAffichage(),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget contenuSection(int idx) => switch (idx) {
      0 => const VueTableauBord(),
      1 => const VueCommandes(),
      2 => const VueCaisses(),
      3 => const VueCatalogue(),
      4 => const VuePersonnel(),
      5 => const VueAnalyses(),
      6 => const VueBenefices(),
      7 => const VueChargesFixes(),
      8 => const VueAchats(),
      9 => const VueTendances(),
      10 => const VueRapport(),
      11 => const VueAlertes(),
      12 => const VueTaches(),
      13 => const VueImpressions(),
      14 => const VueRemisesCaisseOnglets(),
      15 => const VueVentes(),
      16 => const VueSuggestions(),
      17 => const VuePourboires(),
      18 => const VuePaieServeuses(),
      19 => const VueStockCuisine(),
      _ => const VueTableauBord(),
    };

    final contenu = contenuSection(sectionSafe);

    final page = ConfirmationSortie(
      onRetour: sectionSafe != 0
          ? () => setState(() => _section = 0)
          : retourVersAccueil(context, ref, Routes.manager),
      child: AmbianceRole(
        ambiance: Ambiance.manager,
        child: EcranModule(
          titre: _sections[sectionSafe].$3,
          actions: [
            const _SwitcherEtablissement(),
            if (large)
              TextButton.icon(
                onPressed: () => context.go(Routes.serveuse),
                icon: const Icon(Icons.add_shopping_cart),
                label: const Text('Vente au comptoir'),
              )
            else
              IconButton(
                tooltip: 'Vente au comptoir',
                icon: const Icon(Icons.add_shopping_cart),
                onPressed: () => context.go(Routes.serveuse),
              ),
            IconButton(
              tooltip: 'Écran de préparation',
              icon: const Icon(Icons.soup_kitchen_outlined),
              onPressed: () => context.go(Routes.cuisine),
            ),
            const BoutonImprimante(),
            if (large) const BoutonModeAffichage(),
            if (large)
              Tooltip(
                message: connecte
                    ? 'Temps réel connecté'
                    : 'Temps réel indisponible : actualisation toutes les 30 s',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(
                    connecte ? Icons.wifi : Icons.wifi_off,
                    color: connecte ? Neon.emeraude : Neon.ambre,
                  ),
                ),
              ),
          ],
          barreNavigation: large
              ? null
              : NavigationBar(
                  selectedIndex: sectionSafe < 4 ? sectionSafe : 4,
                  labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
                  onDestinationSelected: (i) {
                    if (i == 4) {
                      ouvrirPlus();
                      return;
                    }
                    setState(() => _section = i);
                  },
                  destinations: [
                    for (var i = 0; i < 4; i++)
                      NavigationDestination(
                        icon: icone(i, active: false),
                        selectedIcon: icone(i, active: true),
                        label: _sections[i].$3,
                      ),
                    NavigationDestination(
                      icon: sectionSafe >= 4
                          ? Icon(_sections[sectionSafe].$2)
                          : const Icon(Icons.more_horiz),
                      selectedIcon: sectionSafe >= 4
                          ? Icon(_sections[sectionSafe].$2)
                          : const Icon(Icons.more_horiz),
                      label: sectionSafe >= 4 ? _sections[sectionSafe].$3 : 'Plus',
                    ),
                  ],
                ),
          corps: large
              ? Row(
                  children: [
                    SingleChildScrollView(
                      child: IntrinsicHeight(
                        child: NavigationRail(
                          selectedIndex: sectionSafe,
                          labelType: NavigationRailLabelType.all,
                          onDestinationSelected: (i) => setState(() => _section = i),
                          destinations: [
                            for (var i = 0; i < _sections.length; i++)
                              NavigationRailDestination(
                                icon: icone(i, active: false),
                                selectedIcon: icone(i, active: true),
                                label: Text(_sections[i].$3),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: contenu),
                  ],
                )
              : contenu,
        ),
      ),
    );

    if (_pretesEnAttente.isEmpty && _remisesEnAttente.isEmpty) return page;

    // Priorité aux commandes prêtes (nourriture) ; ensuite les remises de fonds.
    if (_pretesEnAttente.isNotEmpty) {
      return Stack(
        children: [
          page,
          VerrouCommandePreteManager(
            commande: _pretesEnAttente.first,
            enAttente: _pretesEnAttente.length,
            onDismiss: () => setState(() => _pretesEnAttente.removeAt(0)),
          ),
        ],
      );
    }

    return Stack(
      children: [
        page,
        DialogueRemiseCaisse(
          commande: _remisesEnAttente.first,
          onFermer: () => setState(() => _remisesEnAttente.removeAt(0)),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dialog palier de CA
// ─────────────────────────────────────────────────────────────────────────────

class _DialogPalierCA extends StatelessWidget {
  const _DialogPalierCA({required this.montant});
  final int montant;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Neon.carteHaute,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Neon.emeraude, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🎉', style: TextStyle(fontSize: 56)),
            const SizedBox(height: 16),
            const Text(
              'Cap de ventes atteint !',
              style: TextStyle(
                color: Neon.emeraude,
                fontSize: 20,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Félicitations !\nVous venez d\'atteindre le cap de\n${Fcfa.formater(montant)}\nde chiffre d\'affaires aujourd\'hui.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Neon.texte, fontSize: 15, height: 1.65),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Neon.emeraude,
                  foregroundColor: Colors.black,
                  textStyle:
                      const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => Navigator.pop(context),
                child: const Text('Super ! 🚀'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Switcher établissement (multi-restaurant)
// ─────────────────────────────────────────────────────────────────────────────

class _SwitcherEtablissement extends ConsumerWidget {
  const _SwitcherEtablissement();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final restos = ref.watch(restaurantsAccessiblesProvider).valueOrNull ?? [];
    if (restos.length <= 1) return const SizedBox.shrink();

    final actif = ref.watch(restaurantActifManagerProvider);
    final nomActif = actif == null
        ? restos.first.nom
        : restos.firstWhere((r) => r.id == actif, orElse: () => restos.first).nom;

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: PopupMenuButton<String?>(
        tooltip: 'Changer d\'établissement',
        initialValue: actif,
        onSelected: (id) {
          ref.read(restaurantActifManagerProvider.notifier).state = id;
          ref.invalidate(tableauBordProvider);
          ref.invalidate(totauxFinanciersProvider);
          ref.invalidate(tendances30jProvider);
          ref.invalidate(rapportMensuelProvider);
        },
        itemBuilder: (_) => [
          for (final r in restos)
            PopupMenuItem(
              value: r.id == restos.first.id && actif == null ? null : r.id,
              child: Text(r.nom),
            ),
        ],
        child: Chip(
          avatar: const Icon(Icons.store_outlined, size: 16),
          label: Text(nomActif, style: const TextStyle(fontSize: 12)),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }
}

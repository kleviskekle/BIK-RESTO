import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/notifications/alertes_sonores.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../core/router/app_router.dart';
import '../../../../shared/domain/alertes_commandes.dart';
import '../../../../shared/widgets/notifications.dart';
import '../../domain/entities/manager_entities.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/confirmation_sortie.dart';
import '../../../../shared/widgets/ecran_module.dart';
import '../controllers/manager_providers.dart';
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
import '../widgets/vue_tableau_bord.dart';
import '../widgets/vue_tendances.dart';

/// Interface 3 — Web manager : tableau de bord, commandes, caisses.
class TableauBordManagerPage extends ConsumerStatefulWidget {
  const TableauBordManagerPage({super.key, this.sectionInitiale = 0});

  /// Section affichée à l'ouverture (ex. « Utilisateurs » depuis l'admin).
  final int sectionInitiale;

  /// Index de la section « Utilisateurs » (gestion des comptes).
  static const sectionUtilisateurs = 4;

  /// Index de la section « Analyses » (Business Intelligence).
  static const sectionAnalyses = 5;

  @override
  ConsumerState<TableauBordManagerPage> createState() => _TableauBordManagerPageState();
}

class _TableauBordManagerPageState extends ConsumerState<TableauBordManagerPage> {
  late int _section = widget.sectionInitiale.clamp(0, _sections.length - 1);
  final _detecteur = DetecteurTransitions();

  /// Commande prête : sonnerie + vibration + bandeau, pour garder la
  /// visibilité sur les commandes en attente de service.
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
    afficherBandeau(
      context,
      icone: Icons.room_service,
      couleur: Neon.emeraude,
      message: pretes.length == 1
          ? '${pretes.single.libelleNumero} prête, en attente de service'
          : '${pretes.length} commandes prêtes, en attente de service',
      action: 'Voir',
      onAction: () {
        ref.read(filtreCommandesProvider.notifier).state = FiltreCommandes.enCuisine;
        setState(() => _section = 1);
      },
      duree: const Duration(seconds: 8),
    );
  }

  static const _sections = [
    (Icons.dashboard_outlined, Icons.dashboard, 'Tableau de bord'),
    (Icons.receipt_long_outlined, Icons.receipt_long, 'Commandes'),
    (Icons.point_of_sale_outlined, Icons.point_of_sale, 'Caisses'),
    (Icons.menu_book_outlined, Icons.menu_book, 'Catalogue'),
    (Icons.manage_accounts_outlined, Icons.manage_accounts, 'Utilisateurs'),
    (Icons.insights_outlined, Icons.insights, 'Analyses'),
    (Icons.trending_up_outlined, Icons.trending_up, 'Bénéfices & Marges'),
    (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Charges fixes'),
    (Icons.shopping_cart_outlined, Icons.shopping_cart, 'Achats'),
    (Icons.show_chart_outlined, Icons.show_chart, 'Tendances 30j'),
    (Icons.summarize_outlined, Icons.summarize, 'Rapport mensuel'),
    (Icons.notifications_outlined, Icons.notifications, 'Alertes'),
  ];

  @override
  Widget build(BuildContext context) {
    ref.watch(synchroManagerProvider); // temps réel + actualisation de secours
    // Commandes suivies en permanence (quelle que soit la section) pour les alertes.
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
    });
    final connecte = ref.watch(tempsReelManagerProvider);
    final aEncaisser = ref.watch(tableauBordProvider).valueOrNull?.nbAEncaisser ?? 0;
    final large = MediaQuery.sizeOf(context).width >= 900;

    Widget icone(int i, {required bool active}) {
      final icon = Icon(active ? _sections[i].$2 : _sections[i].$1);
      return i == 1 && aEncaisser > 0 ? Badge(label: Text('$aEncaisser'), child: icon) : icon;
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
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 4, 16, 4),
                  child: Text('ANALYSE & FINANCE',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700,
                          letterSpacing: 1.2, color: Neon.gris)),
                ),
                for (final i in [5, 6, 8, 9, 10])
                  ListTile(
                    leading: Icon(_section == i ? _sections[i].$2 : _sections[i].$1),
                    title: Text(_sections[i].$3),
                    selected: _section == i,
                    onTap: () { Navigator.pop(context); setState(() => _section = i); },
                  ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 12, 16, 4),
                  child: Text('GESTION',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700,
                          letterSpacing: 1.2, color: Neon.gris)),
                ),
                for (final i in [4, 7, 11])
                  ListTile(
                    leading: Icon(_section == i ? _sections[i].$2 : _sections[i].$1),
                    title: Text(_sections[i].$3),
                    selected: _section == i,
                    onTap: () { Navigator.pop(context); setState(() => _section = i); },
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final contenu = switch (_section) {
      0  => const VueTableauBord(),
      1  => const VueCommandes(),
      2  => const VueCaisses(),
      3  => const VueCatalogue(),
      4  => const VuePersonnel(),
      5  => const VueAnalyses(),
      6  => const VueBenefices(),
      7  => const VueChargesFixes(),
      8  => const VueAchats(),
      9  => const VueTendances(),
      10 => const VueRapport(),
      11 => const VueAlertes(),
      _  => const VueTableauBord(),
    };

    // Bouton retour : section -> tableau de bord ; admin -> son interface ;
    // sinon confirmation « Quitter BIK Resto ? ».
    // Ambiance : « Dark Cyber ».
    return ConfirmationSortie(
      onRetour: _section != 0
          ? () => setState(() => _section = 0)
          : retourVersAccueil(context, ref, Routes.manager),
      child: AmbianceRole(
      ambiance: Ambiance.manager,
      child: EcranModule(
        titre: _sections[_section].$3,
        actions: [
          const _SwitcherEtablissement(),
          TextButton.icon(
            onPressed: () => context.go(Routes.serveuse),
            icon: const Icon(Icons.add_shopping_cart),
            label: Text(large ? 'Vente au comptoir' : 'Vente'),
          ),
          IconButton(
            tooltip: 'Écran de préparation',
            icon: const Icon(Icons.soup_kitchen_outlined),
            onPressed: () => context.go(Routes.cuisine),
          ),
          Tooltip(
            message:
                connecte ? 'Temps réel connecté' : 'Temps réel indisponible : actualisation toutes les 30 s',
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
                selectedIndex: _section < 4 ? _section : 4,
                labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
                onDestinationSelected: (i) {
                  if (i == 4) { ouvrirPlus(); return; }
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
                    icon: _section >= 4
                        ? Icon(_sections[_section].$2)
                        : const Icon(Icons.more_horiz),
                    selectedIcon: _section >= 4
                        ? Icon(_sections[_section].$2)
                        : const Icon(Icons.more_horiz),
                    label: _section >= 4 ? _sections[_section].$3 : 'Plus',
                  ),
                ],
              ),
        corps: large
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: _section,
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
                  const VerticalDivider(width: 1),
                  Expanded(child: contenu),
                ],
              )
            : contenu,
      ),
      ),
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
              style: const TextStyle(color: Neon.texte, fontSize: 15, height: 1.65),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Neon.emeraude,
                  foregroundColor: Colors.black,
                  textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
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

/// Dropdown qui n'apparaît que si le manager a accès à plus d'un établissement.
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/notifications/alertes_sonores.dart';
import '../../../../core/router/app_router.dart';
import '../../../../shared/domain/alertes_commandes.dart';
import '../../../../shared/widgets/notifications.dart';
import '../../domain/entities/manager_entities.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/confirmation_sortie.dart';
import '../../../../shared/widgets/ecran_module.dart';
import '../controllers/manager_providers.dart';
import '../widgets/vue_caisses.dart';
import '../widgets/vue_analyses.dart';
import '../widgets/vue_catalogue.dart';
import '../widgets/vue_commandes.dart';
import '../widgets/vue_personnel.dart';
import '../widgets/vue_tableau_bord.dart';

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
  ];

  @override
  Widget build(BuildContext context) {
    ref.watch(synchroManagerProvider); // temps réel + actualisation de secours
    // Commandes suivies en permanence (quelle que soit la section) pour les alertes.
    ref.watch(commandesManagerProvider);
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

    final contenu = switch (_section) {
      0 => const VueTableauBord(),
      1 => const VueCommandes(),
      2 => const VueCaisses(),
      3 => const VueCatalogue(),
      4 => const VuePersonnel(),
      _ => const VueAnalyses(),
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
                selectedIndex: _section,
                // 6 sections : libellé seulement sous l'onglet actif (pas de texte coupé).
                labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
                onDestinationSelected: (i) => setState(() => _section = i),
                destinations: [
                  for (var i = 0; i < _sections.length; i++)
                    NavigationDestination(
                      icon: icone(i, active: false),
                      selectedIcon: icone(i, active: true),
                      label: _sections[i].$3,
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

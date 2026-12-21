import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../stock_cuisine/presentation/vue_stock_cuisine.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/mode_affichage.dart';
import '../../../../shared/widgets/ecran_module.dart';
import '../controllers/admin_providers.dart';
import '../widgets/dialogue_gestion_etablissements.dart';
import '../widgets/vue_charges.dart';
import '../widgets/vue_epargne.dart';
import '../widgets/vue_performance.dart';
import '../widgets/vue_previsions.dart';
import '../../../manager/presentation/widgets/vue_benefices.dart';
import '../../../manager/presentation/widgets/vue_charges_fixes.dart';
import '../../../manager/presentation/widgets/vue_pourboires.dart';
import '../widgets/vue_archivage.dart';

/// Interface 4 — Administration : performance des activités, prévisions,
/// charges et plan d'épargne, tous établissements consolidés ou un seul.
class TableauBordAdminPage extends ConsumerStatefulWidget {
  const TableauBordAdminPage({super.key});

  @override
  ConsumerState<TableauBordAdminPage> createState() => _TableauBordAdminPageState();
}

class _TableauBordAdminPageState extends ConsumerState<TableauBordAdminPage> {
  int _section = 0;

  static const _sections = [
    (Icons.insights_outlined, Icons.insights, 'Performance'),
    (Icons.query_stats_outlined, Icons.query_stats, 'Prévisions'),
    (Icons.receipt_outlined, Icons.receipt, 'Charges'),
    (Icons.savings_outlined, Icons.savings, 'Épargne'),
    (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Charges fixes'),
    (Icons.trending_up_outlined, Icons.trending_up, 'Bénéfices & Marges'),
    (Icons.volunteer_activism_outlined, Icons.volunteer_activism, 'Pourboires'),
    (Icons.inventory_2_outlined, Icons.inventory_2, 'Stocks cuisine'),
    (Icons.archive_outlined, Icons.archive, 'Archivage'),
  ];

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.sizeOf(context).width >= 900;
    final etablissements = ref.watch(etablissementsProvider).valueOrNull ?? const [];
    final filtre = ref.watch(filtreEtablissementProvider);

    final contenu = switch (_section) {
      0 => const VuePerformance(),
      1 => const VuePrevisions(),
      2 => const VueCharges(),
      3 => const VueEpargne(),
      4 => const VueChargesFixes(),
      5 => const VueBenefices(),
      6 => const VuePourboires(),
      7 => VueStockCuisine(key: ValueKey(filtre), restaurantId: filtre),
      _ => const VueArchivage(),
    };

    // Ambiance : tableau de bord exécutif (bleu nuit / ardoise / blanc).
    return AmbianceRole(
      ambiance: Ambiance.manager,
      child: EcranModule(
        titre: _sections[_section].$3,
        actions: [
          if (etablissements.length > 1 || filtre != null)
            PopupMenuButton<String?>(
              tooltip: 'Établissement',
              initialValue: filtre,
              onSelected: (v) => ref.read(filtreEtablissementProvider.notifier).state = v,
              itemBuilder: (_) => [
                const PopupMenuItem<String?>(value: null, child: Text('Tous les établissements')),
                for (final e in etablissements) PopupMenuItem<String?>(value: e.id, child: Text(e.nom)),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.store_mall_directory_outlined),
                    if (large) ...[
                      const SizedBox(width: 6),
                      Text(etablissements.where((e) => e.id == filtre).firstOrNull?.nom ?? 'Tous'),
                    ],
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            )
          else if (large && etablissements.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(child: Text(etablissements.first.nom)),
            ),
          IconButton(
            tooltip: 'Gérer les établissements',
            icon: const Icon(Icons.store_outlined),
            onPressed: () => ouvrirGestionEtablissements(context),
          ),
          if (large) ...[
            const BoutonModeAffichage(),
            IconButton(
              tooltip: 'Recommandations (ventes suggérées, vitrine Top)',
              icon: const Icon(Icons.psychology_outlined),
              onPressed: () => context.go('${Routes.manager}?section=suggestions'),
            ),
            IconButton(
              tooltip: 'Analyses (Business Intelligence)',
              icon: const Icon(Icons.insights_outlined),
              onPressed: () => context.go('${Routes.manager}?section=analyses'),
            ),
            IconButton(
              tooltip: 'Gestion des utilisateurs',
              icon: const Icon(Icons.manage_accounts_outlined),
              onPressed: () => context.go('${Routes.manager}?section=utilisateurs'),
            ),
            IconButton(
              tooltip: 'Paie des serveuses (pourboires et commissions)',
              icon: const Icon(Icons.payments_outlined),
              onPressed: () => context.go('${Routes.manager}?section=paie'),
            ),
          ] else
            PopupMenuButton<String>(
              tooltip: 'Plus',
              icon: const Icon(Icons.more_vert),
              onSelected: (section) {
                final mode = ModeAffichage.values.where((m) => m.name == section).firstOrNull;
                if (mode != null) {
                  ref.read(modeAffichageProvider.notifier).choisir(mode);
                } else {
                  context.go('${Routes.manager}?section=$section');
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'suggestions',
                  child: ListTile(leading: Icon(Icons.psychology_outlined), title: Text('Recommandations')),
                ),
                PopupMenuItem(
                  value: 'analyses',
                  child: ListTile(leading: Icon(Icons.insights_outlined), title: Text('Analyses')),
                ),
                PopupMenuItem(
                  value: 'utilisateurs',
                  child: ListTile(leading: Icon(Icons.manage_accounts_outlined), title: Text('Utilisateurs')),
                ),
                PopupMenuItem(
                  value: 'paie',
                  child: ListTile(leading: Icon(Icons.payments_outlined), title: Text('Paie serveuses')),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: 'auto',
                  child: ListTile(leading: Icon(Icons.brightness_auto_outlined), title: Text('Apparence automatique')),
                ),
                PopupMenuItem(
                  value: 'clair',
                  child: ListTile(leading: Icon(Icons.light_mode_outlined), title: Text('Mode clair')),
                ),
                PopupMenuItem(
                  value: 'sombre',
                  child: ListTile(leading: Icon(Icons.dark_mode_outlined), title: Text('Mode sombre')),
                ),
              ],
            ),
          IconButton(
            tooltip: 'Interface manager',
            icon: const Icon(Icons.dashboard_outlined),
            onPressed: () => context.go(Routes.manager),
          ),
        ],
        barreNavigation: large
            ? null
            : NavigationBar(
                selectedIndex: _section,
                onDestinationSelected: (i) => setState(() => _section = i),
                destinations: [
                  for (final s in _sections)
                    NavigationDestination(icon: Icon(s.$1), selectedIcon: Icon(s.$2), label: s.$3),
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
                      for (final s in _sections)
                        NavigationRailDestination(
                          icon: Icon(s.$1),
                          selectedIcon: Icon(s.$2),
                          label: Text(s.$3),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: contenu),
                ],
              )
            : contenu,
      ),
    );
  }
}

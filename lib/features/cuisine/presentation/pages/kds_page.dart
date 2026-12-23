import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/notifications/alertes_sonores.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../auth/domain/entities/role_employe.dart';

import '../../../../shared/widgets/ecran_module.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../../mise_en_place/presentation/alerte_mise_en_place.dart';
import '../../../mise_en_place/presentation/mise_en_place_providers.dart';
import '../../../stock_cuisine/presentation/controle_stock_cuisine.dart';
import '../../../stock_cuisine/presentation/stock_cuisine_providers.dart';
import '../../domain/entities/commande_cuisine.dart';
import '../controllers/kds_providers.dart';
import '../widgets/accuse_reception.dart';
import '../widgets/carte_commande_cuisine.dart';
import '../widgets/carte_historique_cuisine.dart';
import '../widgets/selecteur_postes.dart';
import '../widgets/synthese_grill.dart';

/// Interface 2 — Tablette cuisine : écran KDS temps réel en 3 colonnes.
class KdsPage extends ConsumerWidget {
  const KdsPage({super.key});

  /// « Accepter la commande » : ses articles du poste passent en préparation.
  /// Retourne false si le serveur a refusé (l'alerte reprend alors).
  Future<bool> _accepter(BuildContext context, WidgetRef ref, CommandeCuisine c, Set<String> postes) async {
    final messager = ScaffoldMessenger.of(context);
    final couleurErreur = Theme.of(context).colorScheme.error;
    try {
      await ref.read(kdsProvider.notifier).commencer(c, postes);
      return true;
    } on SessionExpireeFailure catch (f) {
      messager.showSnackBar(SnackBar(content: Text(f.message)));
      await ref.read(sessionControllerProvider.notifier).deconnecter();
      return false;
    } on Failure catch (f) {
      messager.showSnackBar(SnackBar(content: Text(f.message), backgroundColor: couleurErreur));
      return false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kds = ref.watch(kdsProvider);
    final posteImpose = kds.valueOrNull?.posteImpose;
    // Cuisinier : le serveur a déjà filtré sur son poste, pas de filtre local.
    final postes = posteImpose == null ? ref.watch(postesProvider) : const <String>{};
    final connecte = ref.watch(tempsReelConnecteProvider);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final role = session is EmployeConnecte ? session.employe.role : null;

    // Alerte à l'arrivée d'une nouvelle commande.
    ref.listen(kdsProvider, (avant, apres) {
      final anciens = avant?.valueOrNull?.commandes.map((c) => c.id).toSet();
      final nouvelles = apres.valueOrNull?.commandes ?? const <CommandeCuisine>[];
      if (anciens == null) return; // premier chargement
      final arrivees =
          nouvelles.where((c) => !anciens.contains(c.id) && c.lignesDuPoste(postes).isNotEmpty).toList();
      if (arrivees.isEmpty) return;
      // Poste de préparation : l'accusé de réception plein écran s'affiche et
      // sonne en boucle jusqu'à l'acceptation. Manager en supervision : bip + message.
      final sons = ref.read(alertesSonoresProvider);
      final titre = arrivees.length == 1
          ? 'Nouvelle commande n°${arrivees.first.numero ?? ''}'
          : '${arrivees.length} nouvelles commandes';
      sons.notifier(titre: '🔔 $titre', corps: 'BIK Resto — Cuisine');
      if (apres.valueOrNull?.posteImpose == null) {
        sons.bip();
        sons.vibrer();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(titre),
        ));
      }
    });

    // Ambiance : grill (brochettier) ou cuisine sombre à fort contraste.
    final grill = role == RoleEmploye.brochettier || posteImpose == PosteCuisine.grill;

    // Accusé de réception obligatoire (cuisinier, barman, glacier, brochettier) :
    // tant qu'une commande reçue n'est pas acceptée, l'écran est bloqué.
    final aAccepter = kds.valueOrNull?.aAccepter ?? const <CommandeCuisine>[];
    if (aAccepter.isNotEmpty) {
      return AmbianceRole(
        ambiance: grill ? Ambiance.grill : Ambiance.cuisine,
        child: Scaffold(
          body: AccuseReception(
            aAccepter: aAccepter,
            postes: postes,
            onAccepter: (c) => _accepter(context, ref, c, postes),
          ),
        ),
      );
    }

    final preparation = role == RoleEmploye.cuisine || role == RoleEmploye.brochettier;

    // Mise en place (shawarmas préparés d'avance) : le décompte suit les
    // commandes ; plein écran qui sonne quand il faut lancer un lot ou en
    // retirer. Passe juste après l'accusé de réception des commandes.
    final suiviMep = preparation || role == RoleEmploye.manager || role == RoleEmploye.admin;
    final mep = suiviMep ? ref.watch(etatMiseEnPlaceProvider(null)).valueOrNull : null;
    if (suiviMep) {
      ref.listen(kdsProvider, (avant, apres) {
        if (avant?.valueOrNull != apres.valueOrNull) {
          ref.read(etatMiseEnPlaceProvider(null).notifier).rafraichir();
        }
      });
    }
    final reportMep = ref.watch(reportMiseEnPlaceJusquaProvider);
    if (reportMep != null) ref.watch(horlogeProvider);
    if (preparation && miseEnPlaceAFaire(mep, reportMep, DateTime.now())) {
      final p = mep!.aTraiter.first;
      return AmbianceRole(
        ambiance: grill ? Ambiance.grill : Ambiance.cuisine,
        child: Scaffold(body: AlerteMiseEnPlace(key: ValueKey(p.cleAction), preparation: p)),
      );
    }

    // Contrôle des stocks (poste de préparation) : à l'heure de contrôle ou
    // selon les commandes, plein écran qui sonne jusqu'au comptage. Passe
    // après l'accusé de réception des commandes.
    final stock = preparation ? ref.watch(etatStockCuisineProvider(null)).valueOrNull : null;
    final resultatStock = ref.watch(resultatStockProvider);
    final reportStock = ref.watch(reportStockJusquaProvider);
    // Rappel repoussé : on se redessine toutes les 30 s pour qu'il revienne à l'heure.
    if (reportStock != null) ref.watch(horlogeProvider);
    if (preparation && resultatStock != null) {
      return AmbianceRole(
        ambiance: grill ? Ambiance.grill : Ambiance.cuisine,
        child: Scaffold(body: ResultatStockCuisine(etat: resultatStock)),
      );
    }
    if (comptageAFaire(stock, reportStock, DateTime.now())) {
      return AmbianceRole(
        ambiance: grill ? Ambiance.grill : Ambiance.cuisine,
        child: Scaffold(body: ControleStockCuisine(key: ValueKey(stock!.cleRappel), etat: stock)),
      );
    }

    return AmbianceRole(
      ambiance: grill ? Ambiance.grill : Ambiance.cuisine,
      child: EcranModule(
        titre: posteImpose?.libelle ?? 'Préparation · tous postes',
        masquerDeconnexion: true,
        actions: [
          if (role == RoleEmploye.brochettier)
            MediaQuery.sizeOf(context).width >= 600
                ? TextButton.icon(
                    onPressed: () => context.go(Routes.serveuse),
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('Vente Brochettes'),
                  )
                : IconButton(
                    tooltip: 'Vente Brochettes',
                    onPressed: () => context.go(Routes.serveuse),
                    icon: const Icon(Icons.add_shopping_cart),
                  ),
          if (role == RoleEmploye.manager || role == RoleEmploye.admin)
            IconButton(
              tooltip: 'Retour au tableau de bord',
              icon: const Icon(Icons.dashboard_outlined),
              onPressed: () => context.go(accueilPour(role!)),
            ),
          Tooltip(
            message:
                connecte ? 'Temps réel connecté' : 'Temps réel indisponible : actualisation toutes les 30 s',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(
                connecte ? Icons.wifi : Icons.wifi_off,
                color: connecte ? Colors.green.shade600 : Colors.orange.shade800,
              ),
            ),
          ),
          if (kds.hasValue && posteImpose == null)
            IconButton(
              tooltip: 'Postes affichés',
              icon: Badge(
                isLabelVisible: postes.isNotEmpty,
                label: Text('${postes.length}'),
                child: const Icon(Icons.filter_list),
              ),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                builder: (_) => const SelecteurPostes(),
              ),
            ),
          IconButton(
            tooltip: 'Actualiser',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(kdsProvider.notifier).rafraichir(),
          ),
        ],
        corps: kds.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$e', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () => ref.invalidate(kdsProvider),
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            ),
          ),
          // Manager / admin : supervision en lecture seule (seuls les postes agissent).
          data: (tableau) => Column(
            children: [
              if (stock != null) BandeauStockCuisine(etat: stock),
              for (final p in mep?.preparations ?? const []) BandeauMiseEnPlace(preparation: p),
              Expanded(
                child: _Ecran(
                  commandes: tableau.commandes,
                  postes: postes,
                  grill: grill,
                  lectureSeule:
                      posteImpose == null && (role == RoleEmploye.manager || role == RoleEmploye.admin),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Deux onglets : « En cours » (écran de travail : à préparer + en
/// préparation) et « Historique » (commandes terminées, lecture seule).
class _Ecran extends ConsumerWidget {
  const _Ecran({required this.commandes, required this.postes, required this.grill, this.lectureSeule = false});

  final List<CommandeCuisine> commandes;
  final Set<String> postes;
  final bool grill;
  final bool lectureSeule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Dès que tous les articles du poste sont prêts, la commande quitte
    // l'écran de travail pour l'historique.
    final actives = commandes
        .where((c) => c.lignesDuPoste(postes).isNotEmpty && c.etapePour(postes) != StatutCuisine.prete)
        .toList();
    final historique = (ref.watch(historiqueCuisineProvider).valueOrNull ?? const <CommandeCuisine>[])
        .where((c) => c.lignesDuPoste(postes).isNotEmpty)
        .toList();

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerLowest,
            child: TabBar(
              labelStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              tabs: [
                Tab(icon: const Icon(Icons.local_fire_department), text: 'En cours (${actives.length})'),
                Tab(icon: const Icon(Icons.history), text: 'Historique (${historique.length})'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                Column(
                  children: [
                    if (lectureSeule) _BandeauTotalCuisine(commandes: actives),
                    if (grill) SyntheseGrill(commandes: actives),
                    Expanded(child: _EnCours(commandes: actives, postes: postes, lectureSeule: lectureSeule)),
                  ],
                ),
                _Historique(commandes: historique, postes: postes),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Écran de travail : 2 colonnes sur tablette, 2 onglets sur petit écran.
/// Supervision : « Total en cuisine : 85 000 FCFA (6 commandes) ».
class _BandeauTotalCuisine extends StatelessWidget {
  const _BandeauTotalCuisine({required this.commandes});

  final List<CommandeCuisine> commandes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final total = commandes.fold<int>(
      0,
      (s, c) => s + (c.total ?? c.lignes.fold<int>(0, (t, l) => t + (l.montant ?? 0))),
    );
    final n = commandes.length;
    return Container(
      key: const ValueKey('bandeau-total-cuisine'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: couleurs.primaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.visibility_outlined, color: couleurs.onPrimaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: theme.textTheme.titleMedium?.copyWith(color: couleurs.onPrimaryContainer),
                children: [
                  const TextSpan(text: 'Total en cuisine : '),
                  TextSpan(
                    text: Fcfa.formater(total),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  TextSpan(text: ' ($n commande${n > 1 ? 's' : ''})'),
                ],
              ),
            ),
          ),
          Text(
            'Lecture seule',
            style: theme.textTheme.labelMedium?.copyWith(color: couleurs.onPrimaryContainer),
          ),
        ],
      ),
    );
  }
}

class _EnCours extends ConsumerWidget {
  const _EnCours({required this.commandes, required this.postes, this.lectureSeule = false});

  final List<CommandeCuisine> commandes;
  final Set<String> postes;
  final bool lectureSeule;

  static const _etapes = [StatutCuisine.enAttente, StatutCuisine.enPreparation];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maintenant = ref.watch(horlogeProvider).valueOrNull ?? DateTime.now();
    final parEtape = {
      for (final e in _etapes) e: commandes.where((c) => c.etapePour(postes) == e).toList(),
    };

    Widget colonne(StatutCuisine etape) => _Colonne(
          commandes: parEtape[etape]!,
          postes: postes,
          maintenant: maintenant,
          vide: etape == StatutCuisine.enAttente ? 'Aucune commande en attente' : 'Rien en préparation',
          lectureSeule: lectureSeule,
        );

    return LayoutBuilder(builder: (context, contraintes) {
      if (contraintes.maxWidth >= 700) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in _etapes)
              Expanded(
                child: Column(
                  children: [
                    _EnteteColonne(etape: e, nombre: parEtape[e]!.length),
                    Expanded(child: colonne(e)),
                  ],
                ),
              ),
          ],
        );
      }
      return DefaultTabController(
        length: 2,
        child: Column(
          children: [
            TabBar(tabs: [for (final e in _etapes) Tab(text: '${e.libelle} (${parEtape[e]!.length})')]),
            Expanded(child: TabBarView(children: [for (final e in _etapes) colonne(e)])),
          ],
        ),
      );
    });
  }
}

/// Historique du jour : commandes terminées pour ce poste, lecture seule.
class _Historique extends StatelessWidget {
  const _Historique({required this.commandes, required this.postes});

  final List<CommandeCuisine> commandes;
  final Set<String> postes;

  @override
  Widget build(BuildContext context) {
    if (commandes.isEmpty) {
      return Center(
        child: Text('Aucune commande terminée aujourd’hui', style: Theme.of(context).textTheme.bodyLarge),
      );
    }
    return LayoutBuilder(builder: (context, contraintes) {
      final colonnes = (contraintes.maxWidth / 420).floor().clamp(1, 4);
      return GridView.builder(
        padding: const EdgeInsets.all(10),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: colonnes,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          mainAxisExtent: 220,
        ),
        itemCount: commandes.length,
        itemBuilder: (_, i) => CarteHistoriqueCuisine(commande: commandes[i], postes: postes),
      );
    });
  }
}

class _EnteteColonne extends StatelessWidget {
  const _EnteteColonne({required this.etape, required this.nombre});

  final StatutCuisine etape;
  final int nombre;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: theme.colorScheme.surfaceContainerHigh,
      child: Text(
        '${etape.libelle} ($nombre)',
        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _Colonne extends ConsumerWidget {
  const _Colonne({
    required this.commandes,
    required this.postes,
    required this.maintenant,
    required this.vide,
    this.lectureSeule = false,
  });

  final List<CommandeCuisine> commandes;
  final Set<String> postes;
  final DateTime maintenant;
  final String vide;
  final bool lectureSeule;

  Future<void> _executer(BuildContext context, WidgetRef ref, Future<void> action) async {
    final messager = ScaffoldMessenger.of(context);
    final couleurErreur = Theme.of(context).colorScheme.error;
    try {
      await action;
    } on SessionExpireeFailure catch (f) {
      messager.showSnackBar(SnackBar(content: Text(f.message)));
      await ref.read(sessionControllerProvider.notifier).deconnecter();
    } on Failure catch (f) {
      messager.showSnackBar(SnackBar(content: Text(f.message), backgroundColor: couleurErreur));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (commandes.isEmpty) {
      return Center(child: Text(vide, style: Theme.of(context).textTheme.bodyLarge));
    }
    final ctrl = ref.read(kdsProvider.notifier);
    return ListView.separated(
      padding: const EdgeInsets.all(10),
      itemCount: commandes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final c = commandes[i];
        return CarteCommandeCuisine(
          commande: c,
          postes: postes,
          maintenant: maintenant,
          lectureSeule: lectureSeule,
          onAction: () => _executer(
              context,
              ref,
              switch (c.etapePour(postes)) {
                StatutCuisine.enAttente => ctrl.commencer(c, postes),
                // « Prête » : la commande part aussitôt dans l'historique.
                StatutCuisine.enPreparation || StatutCuisine.prete => ctrl.terminer(c, postes),
              }),
          onReculer: () => _executer(context, ref, ctrl.reculer(c, postes)),
          onLigne: (l) => _executer(context, ref, ctrl.basculerLigne(c, l)),
        );
      },
    );
  }
}

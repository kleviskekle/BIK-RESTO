import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/presentation/pages/tableau_bord_admin_page.dart';
import '../../features/auth/domain/entities/role_employe.dart';
import '../../features/auth/presentation/controllers/session_controller.dart';
import '../../features/auth/presentation/pages/chargement_page.dart';
import '../../features/auth/presentation/pages/connexion_page.dart';
import '../../features/cuisine/presentation/pages/kds_page.dart';
import '../../features/manager/presentation/pages/tableau_bord_manager_page.dart';
import '../../features/serveuse/presentation/pages/prise_commande_page.dart';
import '../../shared/widgets/confirmation_sortie.dart';

abstract final class Routes {
  static const chargement = '/';
  static const connexion = '/connexion';
  static const serveuse = '/serveuse';
  static const cuisine = '/cuisine';
  static const manager = '/manager';
  static const admin = '/admin';

  /// Alias historique de [connexion].
  static const login = '/login';
}

/// Interface d'accueil de chaque rôle.
String accueilPour(RoleEmploye role) => switch (role) {
      RoleEmploye.serveuse => Routes.serveuse,
      RoleEmploye.cuisine || RoleEmploye.brochettier => Routes.cuisine,
      RoleEmploye.manager => Routes.manager,
      RoleEmploye.admin => Routes.admin,
      RoleEmploye.inconnu => Routes.connexion,
    };

/// Interfaces accessibles par rôle. Le manager voit la cuisine et fait les
/// ventes au comptoir (Mini-Market, Brochettes...) via la prise de commande ;
/// l'admin voit tout.
Set<String> routesAutorisees(RoleEmploye role) => switch (role) {
      RoleEmploye.serveuse => {Routes.serveuse},
      RoleEmploye.cuisine => {Routes.cuisine},
      // Le brochettier prépare ET vend les Brochettes au grill.
      RoleEmploye.brochettier => {Routes.cuisine, Routes.serveuse},
      RoleEmploye.manager => {Routes.manager, Routes.cuisine, Routes.serveuse},
      RoleEmploye.admin => {Routes.admin, Routes.manager, Routes.cuisine, Routes.serveuse},
      RoleEmploye.inconnu => const {},
    };

/// Règle de navigation unique, dérivée de l'état de session.
///
/// - Session en cours de chargement (ou en erreur) -> écran de chargement.
/// - Aucun employé connecté -> écran de connexion (téléphone + PIN). `/login` y mène aussi.
/// - Employé connecté -> son interface ; toute adresse non autorisée ou
///   inconnue ramène à l'accueil de son rôle.
@visibleForTesting
String? redirection(AsyncValue<EtatSession> session, String? emplacement) {
  final chemin = (emplacement == null || emplacement.isEmpty) ? Routes.chargement : emplacement;
  String? vers(String cible) => chemin == cible ? null : cible;

  return switch (session.valueOrNull) {
    null => vers(Routes.chargement),
    EmployeDeconnecte() => vers(Routes.connexion),
    EmployeConnecte(:final employe) => _redirectionEmploye(employe.role, chemin),
  };
}

/// Employé connecté : son interface, sinon l'écran de connexion (PIN).
///
/// Blindé contre les valeurs nulles à l'exécution : sur le web, un
/// rechargement à chaud peut garder une ancienne version du rôle ou de la
/// table des routes (« Cannot read properties of null (reading 'contains') »).
/// Dans ce cas, et pour tout rôle inconnu, retour à la connexion par PIN.
String? _redirectionEmploye(Object? role, String chemin) {
  String? versConnexion() => chemin == Routes.connexion ? null : Routes.connexion;
  try {
    if (role is! RoleEmploye || role == RoleEmploye.inconnu) return versConnexion();
    // Typé Object? volontairement : vérifié à l'exécution (cf. ci-dessus).
    // ignore: unnecessary_nullable_for_final_variable_declarations
    final Object? autorisees = routesAutorisees(role);
    if (autorisees is! Set<String> || autorisees.isEmpty) return versConnexion();
    return autorisees.contains(chemin) ? null : accueilPour(role);
  } catch (_) {
    return versConnexion();
  }
}

/// Retour vers l'interface d'accueil du rôle quand on n'y est pas (ex. le
/// manager sur l'écran de préparation), sinon null (on est à l'accueil).
VoidCallback? retourVersAccueil(BuildContext context, WidgetRef ref, String route) {
  final etat = ref.watch(sessionControllerProvider).valueOrNull;
  if (etat is! EmployeConnecte) return null;
  final accueil = accueilPour(etat.employe.role);
  return accueil == route ? null : () => context.go(accueil);
}

/// Écran principal d'un rôle : bouton retour = retour à l'accueil du rôle,
/// ou confirmation « Quitter BIK Resto ? » si on y est déjà.
class RetourRole extends ConsumerWidget {
  const RetourRole({super.key, required this.route, required this.child});

  final String route;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ConfirmationSortie(onRetour: retourVersAccueil(context, ref, route), child: child);
}

final routerProvider = Provider<GoRouter>((ref) {
  final rafraichir = ValueNotifier<int>(0);
  ref.listen(sessionControllerProvider, (_, __) => rafraichir.value++);
  ref.onDispose(rafraichir.dispose);

  return GoRouter(
    initialLocation: Routes.chargement,
    refreshListenable: rafraichir,
    redirect: (_, state) => redirection(
      ref.read(sessionControllerProvider),
      // Route inconnue : matchedLocation est vide, on repart du chemin demandé.
      state.matchedLocation.isNotEmpty ? state.matchedLocation : state.uri.path,
    ),
    // Adresse inconnue (lien tapé à la main...) : retour à la page de départ,
    // qui redirige selon la session, au lieu d'une page d'erreur.
    onException: (_, __, routeur) => routeur.go(Routes.chargement),
    routes: [
      GoRoute(path: Routes.login, redirect: (_, __) => Routes.connexion),
      GoRoute(
        path: Routes.chargement,
        builder: (_, __) => const ConfirmationSortie(child: ChargementPage()),
      ),
      GoRoute(
        path: Routes.connexion,
        builder: (_, __) => const ConfirmationSortie(child: ConnexionPage()),
      ),
      GoRoute(path: Routes.serveuse, builder: (_, __) => const PriseCommandePage()),
      GoRoute(path: Routes.cuisine, builder: (_, __) => const RetourRole(route: Routes.cuisine, child: KdsPage())),
      GoRoute(
        path: Routes.manager,
        // /manager?section=utilisateurs : gestion des utilisateurs (lien depuis l'admin)
        builder: (_, state) => TableauBordManagerPage(
          sectionInitiale: switch (state.uri.queryParameters['section']) {
            'utilisateurs' => TableauBordManagerPage.sectionUtilisateurs,
            'analyses' => TableauBordManagerPage.sectionAnalyses,
            'suggestions' => TableauBordManagerPage.sectionSuggestions,
            'paie' => TableauBordManagerPage.sectionPaie,
            'stocks' => TableauBordManagerPage.sectionStockCuisine,
            'defis' => TableauBordManagerPage.sectionDefis,
            'mise-en-place' => TableauBordManagerPage.sectionMiseEnPlace,
            _ => 0,
          },
        ),
      ),
      GoRoute(
        path: Routes.admin,
        builder: (_, __) => const RetourRole(route: Routes.admin, child: TableauBordAdminPage()),
      ),
    ],
  );
});

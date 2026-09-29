import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/alerte_systeme.dart';
import '../../core/router/app_router.dart';
import '../../features/auth/domain/entities/role_employe.dart';
import '../../features/auth/presentation/controllers/session_controller.dart';

/// Au premier démarrage (une fois par lancement de l'application), pour les
/// rôles qui ont un écran bloquant : si des autorisations Android manquent,
/// explique pourquoi et ouvre les réglages correspondants.
class GardienAutorisations extends ConsumerStatefulWidget {
  const GardienAutorisations({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<GardienAutorisations> createState() => _GardienAutorisationsState();
}

class _GardienAutorisationsState extends ConsumerState<GardienAutorisations> {
  static bool _dejaDemande = false;

  Future<void> _verifier(EtatSession? session) async {
    if (_dejaDemande || session is! EmployeConnecte) return;
    final role = session.employe.role;
    if (!{RoleEmploye.serveuse, RoleEmploye.cuisine, RoleEmploye.brochettier}.contains(role)) return;
    _dejaDemande = true;

    final systeme = ref.read(alerteSystemeProvider);
    final permissions = await systeme.permissions();
    if (permissions == null || permissions.completes) return;
    // Laisse l'écran d'accueil du rôle s'afficher avant la fenêtre.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final contexte = ref.read(routerProvider).routerDelegate.navigatorKey.currentContext;
    if (contexte == null || !contexte.mounted) return;
    await showDialog<void>(
      context: contexte,
      barrierDismissible: false,
      builder: (_) => _DialogueAutorisations(systeme: systeme, initiales: permissions),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionControllerProvider, (_, suivant) => _verifier(suivant.valueOrNull));
    return widget.child;
  }
}

class _DialogueAutorisations extends StatefulWidget {
  const _DialogueAutorisations({required this.systeme, required this.initiales});

  final AlerteSysteme systeme;
  final PermissionsAlerte initiales;

  @override
  State<_DialogueAutorisations> createState() => _DialogueAutorisationsState();
}

class _DialogueAutorisationsState extends State<_DialogueAutorisations> {
  late PermissionsAlerte _p = widget.initiales;
  late final AppLifecycleListener _cycle;

  @override
  void initState() {
    super.initState();
    // Retour des réglages Android : on relit l'état.
    _cycle = AppLifecycleListener(onResume: _relire);
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  Future<void> _relire() async {
    final p = await widget.systeme.permissions();
    if (p == null || !mounted) return;
    setState(() => _p = p);
    if (p.completes) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget ligne(bool accorde, IconData icone, String titre, String detail, ReglageAlerte reglage) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icone, color: accorde ? Colors.green.shade700 : theme.colorScheme.primary),
          title: Text(titre, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(detail),
          trailing: accorde
              ? Icon(Icons.check_circle, color: Colors.green.shade700)
              : FilledButton.tonal(
                  onPressed: () => widget.systeme.ouvrirReglage(reglage),
                  child: const Text('Activer'),
                ),
        );

    return AlertDialog(
      icon: const Icon(Icons.notifications_active_outlined, size: 36),
      title: const Text('Ne manquez aucune commande'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Pour que l’écran des commandes s’affiche tout seul, même quand le téléphone '
              'est en veille ou sur une autre application, merci d’autoriser :',
            ),
            const SizedBox(height: 8),
            ligne(_p.notifications, Icons.notifications_outlined, 'Notifications',
                'Sonnerie et alerte des commandes.', ReglageAlerte.notifications),
            ligne(_p.superposition, Icons.layers_outlined, 'Afficher par-dessus les autres applications',
                'Ramène l’écran des commandes au premier plan.', ReglageAlerte.superposition),
            ligne(_p.pleinEcran, Icons.fullscreen, 'Notifications plein écran',
                'Affichage même sur l’écran verrouillé.', ReglageAlerte.pleinEcran),
            ligne(_p.batterie, Icons.battery_charging_full, 'Pas de restriction de batterie',
                'Réception des commandes écran éteint.', ReglageAlerte.batterie),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Plus tard')),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/controllers/session_controller.dart';
import '../../features/appels/presentation/panneau_appels.dart';
import '../../features/equipe/presentation/challenge_equipe.dart';
import 'marque_bik.dart';

/// Squelette commun aux 4 interfaces : barre avec l'employé connecté
/// et bouton de déconnexion (retour à l'écran PIN).
class EcranModule extends ConsumerWidget {
  const EcranModule({
    super.key,
    required this.titre,
    required this.corps,
    this.actions = const [],
    this.barreNavigation,
    this.masquerDeconnexion = false,
  });

  final String titre;
  final Widget corps;
  final List<Widget> actions;
  final Widget? barreNavigation;

  /// Cache le bouton « Se déconnecter » de la barre pour éviter les
  /// déconnexions accidentelles (usage : écran cuisine).
  final bool masquerDeconnexion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(sessionControllerProvider).valueOrNull;
    final employe = etat is EmployeConnecte ? etat.employe : null;
    final ecranLarge = MediaQuery.sizeOf(context).width >= 480;
    // Les boutons texte de la barre prennent la couleur de texte de la barre
    // (sinon : couleur primaire, illisible sur une barre sombre ou bleu nuit).
    final couleurBarre = Theme.of(context).appBarTheme.foregroundColor;
    Widget adapter(Widget action) => couleurBarre == null
        ? action
        : TextButtonTheme(
            data: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: couleurBarre)),
            child: action,
          );

    return Scaffold(
      bottomNavigationBar: barreNavigation,
      appBar: AppBar(
        title: Text(titre),
        actions: [
          ...actions.map(adapter),
          if (employe != null && ecranLarge)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(child: Text(employe.nom)),
            ),
          // Challenge & Performances Équipe : classement, serveuse du mois (tous les rôles)
          IconButton(
            tooltip: 'Challenge & classement',
            icon: const Icon(Icons.emoji_events_outlined),
            onPressed: () => ouvrirChallenge(context),
          ),
          // Appels & Équipes : appeler un collègue (tous les rôles)
          IconButton(
            tooltip: 'Appels & Équipes',
            icon: const Icon(Icons.notifications_active_outlined),
            onPressed: () => ouvrirAppels(context, ref),
          ),
          // Profil de l'employé + « À propos » (BIK Resto — Business Intelligence By Klevis)
          IconButton(
            tooltip: 'Profil et à propos',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () => afficherProfilEtAPropos(
              context,
              employe: employe?.nom,
              role: employe?.role.libelle,
              etablissement: etat is EmployeConnecte ? etat.restaurant.nom : null,
              onDeconnexion: () => ref.read(sessionControllerProvider.notifier).deconnecter(),
            ),
          ),
          // Téléphone : la déconnexion reste accessible depuis le profil.
          if (ecranLarge && !masquerDeconnexion)
            IconButton(
              tooltip: 'Se déconnecter',
              icon: const Icon(Icons.logout),
              onPressed: () => ref.read(sessionControllerProvider.notifier).deconnecter(),
            ),
        ],
      ),
      body: SafeArea(child: corps),
    );
  }
}

/// Contenu provisoire listant les fonctionnalités prévues d'un module.
class FonctionnalitesAVenir extends StatelessWidget {
  const FonctionnalitesAVenir({super.key, required this.icone, required this.elements});

  final IconData icone;
  final List<String> elements;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(24),
          children: [
            Icon(icone, size: 56, color: theme.colorScheme.primary),
            const SizedBox(height: 12),
            Text('Module en construction', textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            for (final e in elements)
              ListTile(
                dense: true,
                leading: const Icon(Icons.check_circle_outline),
                title: Text(e),
              ),
          ],
        ),
      ),
    );
  }
}

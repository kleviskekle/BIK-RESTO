import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_constants.dart';
import 'core/notifications/veille_commandes.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/mode_affichage.dart';
import 'features/appels/presentation/couche_appels.dart';
import 'features/taches/presentation/couche_taches.dart';
import 'shared/widgets/couche_mise_a_jour.dart';
import 'shared/widgets/gardien_autorisations.dart';

class RestoApp extends ConsumerWidget {
  const RestoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(veilleCommandesProvider);
    final mode = ref.watch(modeAffichageProvider);
    // Palette Neon + ambiances : appliquées avant la construction des écrans ;
    // la clé reconstruit tout l'arbre (widgets const compris) au changement.
    AppTheme.appliquerMode(mode);
    return MaterialApp.router(
      key: ValueKey(mode),
      title: AppConstants.nomApplication,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.clair(),
      darkTheme: AppTheme.sombre(),
      themeMode: switch (mode) {
        ModeAffichage.auto => ThemeMode.system,
        ModeAffichage.clair => ThemeMode.light,
        ModeAffichage.sombre => ThemeMode.dark,
      },
      routerConfig: ref.watch(routerProvider),
      builder: (_, enfant) => CoucheMiseAJour(
        child: CoucheAppels(
          child: CoucheTaches(
            child: GardienAutorisations(child: enfant ?? const SizedBox()),
          ),
        ),
      ),
    );
  }
}

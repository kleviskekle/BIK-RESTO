import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_constants.dart';
import 'core/notifications/veille_commandes.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/appels/presentation/couche_appels.dart';
import 'shared/widgets/gardien_autorisations.dart';

class RestoApp extends ConsumerWidget {
  const RestoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Écrans bloquants ramenés au premier plan quand l'application est en
    // arrière-plan ou l'écran verrouillé (Android).
    ref.watch(veilleCommandesProvider);
    return MaterialApp.router(
      title: AppConstants.nomApplication,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.clair(),
      darkTheme: AppTheme.sombre(),
      routerConfig: ref.watch(routerProvider),
      // Appels entre équipes au-dessus de tout, puis demande des autorisations.
      builder: (_, enfant) => CoucheAppels(child: GardienAutorisations(child: enfant ?? const SizedBox())),
    );
  }
}

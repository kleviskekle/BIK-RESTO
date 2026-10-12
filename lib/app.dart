import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_constants.dart';
import 'core/notifications/veille_commandes.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/appels/presentation/couche_appels.dart';
import 'features/taches/presentation/couche_taches.dart';
import 'shared/widgets/gardien_autorisations.dart';

class RestoApp extends ConsumerWidget {
  const RestoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(veilleCommandesProvider);
    return MaterialApp.router(
      title: AppConstants.nomApplication,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.clair(),
      darkTheme: AppTheme.sombre(),
      routerConfig: ref.watch(routerProvider),
      builder: (_, enfant) => CoucheAppels(
        child: CoucheTaches(
          child: GardienAutorisations(child: enfant ?? const SizedBox()),
        ),
      ),
    );
  }
}

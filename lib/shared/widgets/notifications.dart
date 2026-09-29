import 'package:flutter/material.dart';

import '../domain/alertes_commandes.dart';
import '../domain/type_commande.dart';

int _dernierBandeau = 0;

/// Bandeau de notification en haut de l'écran, masqué automatiquement.
void afficherBandeau(
  BuildContext context, {
  required IconData icone,
  required String message,
  Color? couleur,
  String? action,
  VoidCallback? onAction,
  Duration duree = const Duration(seconds: 5),
}) {
  final messager = ScaffoldMessenger.maybeOf(context);
  if (messager == null) return;
  final theme = Theme.of(context);
  final fond = couleur ?? theme.colorScheme.inverseSurface;
  final texte = ThemeData.estimateBrightnessForColor(fond) == Brightness.dark ? Colors.white : Colors.black;
  final numero = ++_dernierBandeau;

  messager
    ..hideCurrentMaterialBanner()
    ..showMaterialBanner(MaterialBanner(
      backgroundColor: fond,
      leading: Icon(icone, color: texte, size: 28),
      content: Text(
        message,
        style: theme.textTheme.titleMedium?.copyWith(color: texte, fontWeight: FontWeight.w700),
      ),
      actions: [
        if (action != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: texte),
            onPressed: () {
              messager.hideCurrentMaterialBanner();
              onAction?.call();
            },
            child: Text(action),
          ),
        IconButton(
          tooltip: 'Fermer',
          color: texte,
          onPressed: messager.hideCurrentMaterialBanner,
          icon: const Icon(Icons.close),
        ),
      ],
    ));

  Future<void>.delayed(duree, () {
    // Ne masque que ce bandeau-ci, pas un plus récent.
    if (numero == _dernierBandeau && messager.mounted) messager.hideCurrentMaterialBanner();
  });
}

/// Fenêtre « commande(s) prête(s) à servir » pour la serveuse.
Future<void> afficherCommandesPretes(BuildContext context, List<AlerteCommande> pretes) {
  final theme = Theme.of(context);
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(Icons.room_service, size: 48, color: Colors.green.shade700),
      title: Text(pretes.length == 1 ? 'Commande prête à servir' : '${pretes.length} commandes prêtes'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final a in pretes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(
                    a.numero == null ? '–' : 'N°${a.numero}',
                    style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w900),
                  ),
                  Text(
                    a.type == TypeCommande.surPlace ? 'Sur place' : 'À emporter',
                    style: theme.textTheme.titleMedium,
                  ),
                ],
              ),
            ),
        ],
      ),
      actions: [
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.check),
          label: const Text('Je m’en occupe'),
        ),
      ],
    ),
  );
}

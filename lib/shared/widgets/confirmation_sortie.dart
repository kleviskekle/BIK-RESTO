import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_constants.dart';

/// Bouton retour Android sur un écran principal :
///  1. [onRetour] non null : retour interne (onglet, section, écran d'accueil
///     du rôle) — on ne quitte pas ;
///  2. sinon : « Quitter BIK Resto ? » ; « Quitter » ferme l'application.
/// Les dialogues et tiroirs ouverts par-dessus se ferment normalement (ce
/// sont des pages de la pile) ; ce widget n'agit que sur la page principale.
/// Sur le web, le bouton « précédent » du navigateur n'est pas intercepté.
class ConfirmationSortie extends StatelessWidget {
  const ConfirmationSortie({super.key, required this.child, this.onRetour});

  final Widget child;

  /// Retour interne prioritaire (null = on est sur l'écran d'accueil).
  final VoidCallback? onRetour;

  static bool _dialogueOuvert = false;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return child;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (dejaFerme, _) {
        if (dejaFerme) return;
        if (onRetour != null) {
          onRetour!();
          return;
        }
        demanderSortie(context);
      },
      child: child,
    );
  }

  /// Affiche la confirmation ; ferme l'application si l'utilisateur confirme.
  static Future<void> demanderSortie(BuildContext context) async {
    if (_dialogueOuvert) return;
    _dialogueOuvert = true;
    try {
      final quitter = await showDialog<bool>(
        context: context,
        builder: (_) => const DialogueSortie(),
      );
      if (quitter == true) await SystemNavigator.pop();
    } finally {
      _dialogueOuvert = false;
    }
  }
}

class DialogueSortie extends StatelessWidget {
  const DialogueSortie({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      icon: DecoratedBox(
        decoration: BoxDecoration(color: couleurs.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Icon(Icons.logout_rounded, size: 28, color: couleurs.primary),
        ),
      ),
      title: const Text('Quitter ${AppConstants.nomApplication} ?', textAlign: TextAlign.center),
      titleTextStyle: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: couleurs.onSurface),
      content: Text(
        'Voulez-vous vraiment sortir de l’application ${AppConstants.nomApplication} ?',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(color: couleurs.onSurfaceVariant),
      ),
      actionsAlignment: MainAxisAlignment.center,
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      actions: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annuler'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Quitter'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

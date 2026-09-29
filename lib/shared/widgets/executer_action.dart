import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/failures.dart';
import '../../features/auth/presentation/controllers/session_controller.dart';

/// Exécute [action] et affiche le résultat en SnackBar.
/// Session expirée -> retour à l'écran PIN. Renvoie true en cas de succès.
Future<bool> executerAction(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() action, {
  String? messageSucces,
}) async {
  final messager = ScaffoldMessenger.of(context);
  final couleurErreur = Theme.of(context).colorScheme.error;
  try {
    await action();
    if (messageSucces != null) {
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageSucces)));
    }
    return true;
  } on SessionExpireeFailure catch (f) {
    messager
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(f.message)));
    await ref.read(sessionControllerProvider.notifier).deconnecter();
  } on Failure catch (f) {
    messager
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(f.message), backgroundColor: couleurErreur));
  }
  return false;
}

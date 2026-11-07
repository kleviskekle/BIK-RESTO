import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'failures.dart';

bool _estErreurJwt(String? message) {
  if (message == null) return false;
  final m = message.toLowerCase();
  return m.contains('jwt expired') ||
      m.contains('token is expired') ||
      m.contains('invalid jwt');
}

/// Tente un rafraîchissement de session puis réessaie [action].
/// Lève [SessionExpireeFailure] si le rafraîchissement échoue.
Future<T> _rafraichirEtReessayer<T>(Future<T> Function() action) async {
  try {
    await Supabase.instance.client.auth.refreshSession();
    return await action();
  } catch (_) {
    throw const SessionExpireeFailure();
  }
}

/// Exécute un appel Supabase et convertit les exceptions techniques en
/// `Failure` affichables. À utiliser dans toutes les implémentations de
/// repository.
Future<T> executerRequete<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on Failure {
    rethrow;
  } on AuthException catch (e) {
    if (_estErreurJwt(e.message)) return _rafraichirEtReessayer(action);
    if (e.message.toLowerCase().contains('anonymous')) {
      throw const ServeurFailure(
        'Connexions anonymes désactivées sur Supabase (Authentication > Providers).',
      );
    }
    throw ServeurFailure(e.message);
  } on PostgrestException catch (e) {
    // PGRST301 = JWT expired côté PostgREST
    if (e.code == 'PGRST301' || _estErreurJwt(e.message)) {
      return _rafraichirEtReessayer(action);
    }
    if (e.code == 'PGRST202') {
      throw const ServeurFailure(
        'Fonctions SQL absentes : exécutez les scripts de supabase/migrations.',
      );
    }
    throw MetierFailure.depuisCodeServeur(e.message) ?? ServeurFailure(e.message);
  } on StorageException catch (e) {
    throw ServeurFailure(
      e.statusCode == '403' || e.message.toLowerCase().contains('row-level security')
          ? "Envoi d'image refusé : réservé au manager (migration 015 exécutée ?)."
          : "Envoi d'image impossible : ${e.message}",
    );
  } catch (e, st) {
    debugPrint('executerRequete — erreur non gérée : $e\n$st');
    throw const ReseauFailure();
  }
}

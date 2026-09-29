import 'package:supabase_flutter/supabase_flutter.dart';

import 'failures.dart';

/// Exécute un appel Supabase et convertit les exceptions techniques en
/// `Failure` affichables. À utiliser dans toutes les implémentations de
/// repository.
Future<T> executerRequete<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on Failure {
    rethrow;
  } on AuthException catch (e) {
    if (e.message.toLowerCase().contains('anonymous')) {
      throw const ServeurFailure(
        'Connexions anonymes désactivées sur Supabase (Authentication > Providers).',
      );
    }
    throw ServeurFailure(e.message);
  } on PostgrestException catch (e) {
    if (e.code == 'PGRST202') {
      throw const ServeurFailure(
        'Fonctions SQL absentes : exécutez les scripts de supabase/migrations.',
      );
    }
    throw MetierFailure.depuisCodeServeur(e.message) ?? ServeurFailure(e.message);
  } on StorageException catch (e) {
    throw ServeurFailure(
      e.statusCode == '403' || e.message.toLowerCase().contains('row-level security')
          ? 'Envoi d’image refusé : réservé au manager (migration 015 exécutée ?).'
          : 'Envoi d’image impossible : ${e.message}',
    );
  } catch (_) {
    throw const ReseauFailure();
  }
}

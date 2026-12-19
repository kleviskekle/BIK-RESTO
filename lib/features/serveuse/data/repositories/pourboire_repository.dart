import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/pourboire.dart';

/// Portefeuille « Pourboire » de l'employé connecté (migration 081).
class PourboireRepository {
  const PourboireRepository(this._client);

  final SupabaseClient _client;

  Future<PourboireSolde> monPourboire() => executerRequete(() async {
        final r = await _client.rpc('mon_pourboire');
        return PourboireSolde.depuisJson(Map<String, dynamic>.from(r as Map));
      });
}

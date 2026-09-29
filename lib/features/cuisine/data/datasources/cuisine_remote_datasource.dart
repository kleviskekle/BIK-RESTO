import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/realtime/temps_reel_commandes.dart';
import '../../domain/repositories/cuisine_repository.dart';

/// Appels RPC de la migration 003 + canal Supabase Realtime.
class CuisineRemoteDataSource {
  const CuisineRemoteDataSource(this._client);

  final SupabaseClient _client;

  /// `{"poste": ..., "commandes": [...]}` (migration 005).
  Future<Map<String, dynamic>> commandesCuisine() async {
    final resultat = await _client.rpc('commandes_cuisine');
    return Map<String, dynamic>.from(resultat as Map);
  }

  Future<Map<String, dynamic>> historiqueCuisine() async {
    final resultat = await _client.rpc('historique_cuisine');
    return Map<String, dynamic>.from(resultat as Map);
  }

  Future<List<Map<String, dynamic>>> listerActivites() async {
    final lignes = await _client.rpc('lister_activites') as List<dynamic>;
    return lignes.cast<Map<String, dynamic>>();
  }

  Future<void> majStatut(String commandeId, String statut, [List<String>? lignes]) =>
      _client.rpc('maj_statut_cuisine', params: {
        'p_commande_id': commandeId,
        'p_statut': statut,
        'p_lignes': lignes,
      });

  Stream<EvenementTempsReel> suivreCommandes(String restaurantId) =>
      suivreCommandesEtablissement(_client, restaurantId, nomCanal: 'kds');
}

import 'package:supabase_flutter/supabase_flutter.dart';

class SuggestionRemoteDataSource {
  const SuggestionRemoteDataSource(this._client);

  final SupabaseClient _client;

  /// Appelle suggestion_produits(p_produit_ids, p_commande_id).
  /// Le dernier id de [produitIds] est l'article qui vient d'être ajouté.
  Future<Object?> suggererProduit(List<String> produitIds, {String? commandeId}) async {
    return _client.rpc('suggestion_produits', params: {
      'p_produit_ids': produitIds,
      'p_commande_id': commandeId,
    });
  }

  /// Enregistre toutes les suggestions acceptées d'une commande en un appel.
  /// Les commissions sont calculées par le serveur.
  Future<void> enregistrerSuggestions({
    required String commandeId,
    required List<Map<String, dynamic>> items,
  }) async {
    await _client.rpc('enregistrer_suggestions_commande', params: {
      'p_commande_id': commandeId,
      'p_items': items,
    });
  }

  /// Crédit manuel idempotent (le serveur crédite déjà à l'encaissement).
  Future<void> crediterCommissions(String commandeId) async {
    await _client.rpc('crediter_commissions', params: {'p_commande_id': commandeId});
  }

  /// Menus du moment pour l'écran Top : plats très vendus mélangés avec
  /// accompagnement, bière, boisson, glace ou menu complet (migration 093).
  Future<Object?> menusDuMoment({int limite = 12}) =>
      _client.rpc('menus_du_moment', params: {'p_limite': limite});

  Future<Map<String, dynamic>> monWallet() async {
    final raw = await _client.rpc('mon_wallet');
    return Map<String, dynamic>.from(raw as Map);
  }

  /// Appelle enregistrer_evenement_suggestion (affiche / refuse / accepte).
  Future<void> enregistrerEvenement({
    required String type,
    required String produitId,
    String? regleId,
    String? declencheurId,
    String? commandeId,
    bool estCombo = false,
  }) async {
    await _client.rpc('enregistrer_evenement_suggestion', params: {
      'p_type': type,
      'p_produit_id': produitId,
      'p_regle_id': regleId,
      'p_declencheur_id': declencheurId,
      'p_commande_id': commandeId,
      'p_est_combo': estCombo,
    });
  }
}

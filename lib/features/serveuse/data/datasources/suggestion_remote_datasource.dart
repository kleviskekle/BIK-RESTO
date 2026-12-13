import 'package:supabase_flutter/supabase_flutter.dart';

class SuggestionRemoteDataSource {
  const SuggestionRemoteDataSource(this._client);

  final SupabaseClient _client;

  /// Appelle suggestion_produits(p_produit_ids jsonb).
  Future<Object?> suggererProduit(List<String> produitIds) async {
    return _client.rpc(
      'suggestion_produits',
      params: {'p_produit_ids': produitIds},
    );
  }

  /// Appelle enregistrer_suggestion après l'envoi d'une commande.
  Future<void> enregistrerSuggestion({
    required String commandeId,
    required String produitId,
    String? regleId,
    required double commissionPercent,
    required int commissionMontantFcfa,
  }) async {
    await _client.rpc('enregistrer_suggestion', params: {
      'p_commande_id': commandeId,
      'p_produit_id': produitId,
      'p_regle_id': regleId,
      'p_commission_percent': commissionPercent,
      'p_commission_montant_cfa': commissionMontantFcfa,
    });
  }

  /// Appelle crediter_commissions après l'encaissement d'une commande.
  Future<void> crediterCommissions(String commandeId) async {
    await _client.rpc(
      'crediter_commissions',
      params: {'p_commande_id': commandeId},
    );
  }

  /// Appelle mon_wallet et renvoie la Map brute.
  Future<Map<String, dynamic>> monWallet() async {
    final raw = await _client.rpc('mon_wallet');
    return Map<String, dynamic>.from(raw as Map);
  }

  /// Appelle enregistrer_evenement_suggestion (affiche / refuse).
  Future<void> enregistrerEvenement({
    required String type,
    required String produitId,
    String? regleId,
  }) async {
    await _client.rpc('enregistrer_evenement_suggestion', params: {
      'p_type':       type,
      'p_produit_id': produitId,
      'p_regle_id':   regleId,
    });
  }
}

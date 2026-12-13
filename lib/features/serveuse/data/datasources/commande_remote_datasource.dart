import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/realtime/temps_reel_commandes.dart';

/// Appels aux fonctions RPC de la migration 002.
class CommandeRemoteDataSource {
  const CommandeRemoteDataSource(this._client);

  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> listerProduits() async {
    final lignes = await _client.rpc('lister_produits_vente') as List<dynamic>;
    return lignes.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> creerCommande({
    required String commandeId,
    required String typeCommande,
    required String numTable,
    required List<Map<String, dynamic>> lignes,
    String? modePaiement,
  }) async {
    final resultat = await _client.rpc('creer_commande', params: {
      'p_commande_id': commandeId,
      'p_type_commande': typeCommande,
      'p_num_table': numTable,
      'p_lignes': lignes,
      // Vente directe (brochettier) : mode de paiement (migration 019)
      if (modePaiement != null) 'p_mode_paiement': modePaiement,
    });
    return Map<String, dynamic>.from(resultat as Map);
  }

  Future<List<Map<String, dynamic>>> mesCommandesDuJour({int heures = 48}) async {
    final lignes = await _client.rpc(
      'mes_commandes_du_jour',
      params: {'p_heures': heures},
    ) as List<dynamic>;
    return lignes.cast<Map<String, dynamic>>();
  }

  Future<void> confirmerRecuperation(String commandeId, String modePaiement) => _client.rpc(
        'confirmer_recuperation',
        params: {'p_commande_id': commandeId, 'p_mode_paiement': modePaiement},
      );

  /// Encaissement direct d'une de ses commandes (migration 023).
  Future<void> encaisserCommande(String commandeId, String modePaiement) => _client.rpc(
        'encaisser_commande',
        params: {'p_commande_id': commandeId, 'p_mode_paiement': modePaiement},
      );

  Future<void> demanderRemiseCaisse(String commandeId, int montant) => _client.rpc(
        'demander_remise_caisse',
        params: {'p_commande_id': commandeId, 'p_montant': montant},
      );

  /// La RLS ne transmet à une serveuse que ses propres commandes.
  Stream<EvenementTempsReel> suivreMesCommandes(String restaurantId) =>
      suivreCommandesEtablissement(_client, restaurantId);
}

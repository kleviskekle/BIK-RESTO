import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/pourboires_equipe.dart';

/// Pilotage manager du portefeuille « Pourboire » des serveuses (migration 081).
class PourboiresEquipeRepository {
  const PourboiresEquipeRepository(this._client);

  final SupabaseClient _client;

  Future<PourboiresEquipe> lire() => executerRequete(() async {
        final r = await _client.rpc('pourboires_equipe');
        return PourboiresEquipe.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  Future<void> enregistrerMontant(int montant) => executerRequete(
      () => _client.rpc('enregistrer_montant_pourboire', params: {'p_montant': montant}));

  /// Marque [montant] comme remis à la serveuse ; renvoie son nouveau solde.
  Future<int> payer({required String utilisateurId, required int montant}) =>
      executerRequete(() async {
        final r = await _client.rpc('payer_pourboire', params: {
          'p_utilisateur_id': utilisateurId,
          'p_montant': montant,
        });
        return (r as num).round();
      });
}

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/suivi_remises.dart';

/// Suivi des remises de caisse par serveuse (migration 083).
class SuiviRemisesRepository {
  const SuiviRemisesRepository(this._client);

  final SupabaseClient _client;

  /// [jour] null = journée de service en cours (6 h -> 6 h, heure de Lomé).
  Future<SuiviRemises> lire({DateTime? jour}) => executerRequete(() async {
        final r = await _client.rpc('suivi_remises_caisse', params: {
          if (jour != null)
            'p_jour': '${jour.year.toString().padLeft(4, '0')}-'
                '${jour.month.toString().padLeft(2, '0')}-${jour.day.toString().padLeft(2, '0')}',
        });
        return SuiviRemises.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  /// Le manager a l'argent de la commande en main (en attente, refusée ou
  /// jamais envoyée par la serveuse).
  Future<void> recevoir(String commandeId) => executerRequete(
      () => _client.rpc('recevoir_fonds_commande', params: {'p_commande_id': commandeId}));

  /// Refuse une remise en attente (l'argent n'est pas arrivé).
  Future<void> refuser(String commandeId) => executerRequete(
      () => _client.rpc('refuser_remise_caisse', params: {'p_commande_id': commandeId}));
}

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/paie_serveuses.dart';

/// Récapitulatif de paie des serveuses (migration 083) : pourboires et
/// commissions du Menu Top, par semaine, avec ce qui a déjà été remis.
class PaieServeusesRepository {
  const PaieServeusesRepository(this._client);

  final SupabaseClient _client;

  /// Semaine qui contient [jour] (semaine en cours si null).
  Future<PaieServeuses> lire({String? jour}) => executerRequete(() async {
        final r = await _client.rpc('paie_serveuses', params: {'p_semaine': jour});
        return PaieServeuses.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  /// Enregistre ce que le manager remet en main propre à la serveuse.
  Future<SoldesPaie> payer({
    required String utilisateurId,
    required int pourboire,
    required int commission,
  }) =>
      executerRequete(() async {
        final r = await _client.rpc('payer_paie', params: {
          'p_utilisateur_id': utilisateurId,
          'p_pourboire': pourboire,
          'p_commission': commission,
        });
        return SoldesPaie.depuisJson(Map<String, dynamic>.from(r as Map));
      });
}

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/ventes_semaine.dart';

/// Ventes encaissées jour par jour de la semaine en cours (migration 089).
class VentesSemaineRepository {
  const VentesSemaineRepository(this._client);

  final SupabaseClient _client;

  Future<VentesSemaine> lire({String? restaurantId}) => executerRequete(() async {
        final r = await _client.rpc('ventes_semaine',
            params: restaurantId != null ? {'p_restaurant_id': restaurantId} : {});
        return VentesSemaine.depuisJson(Map<String, dynamic>.from(r as Map));
      });
}

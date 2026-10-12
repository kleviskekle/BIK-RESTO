import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/executer_requete.dart';
import '../../../core/realtime/temps_reel_commandes.dart';
import '../../../shared/domain/evenement_temps_reel.dart';
import '../domain/tache_programmee.dart';
import '../domain/taches_repository.dart';
import 'tache_model.dart';

class TachesRepositoryImpl implements TachesRepository {
  const TachesRepositoryImpl(this._client);

  final SupabaseClient _client;

  static List<Map<String, dynamic>> _liste(Object? v) =>
      (v as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();

  @override
  Future<List<TacheProgrammee>> listerTachesManager() =>
      executerRequete(() async => _liste(await _client.rpc('lister_taches_manager'))
          .map(TacheModel.fromMap)
          .toList());

  @override
  Future<List<TacheProgrammee>> mesTachesActives() =>
      executerRequete(() async => _liste(await _client.rpc('mes_taches_actives'))
          .map(TacheModel.fromMap)
          .toList());

  @override
  Future<List<TacheProgrammee>> mesTachesServeuse() =>
      executerRequete(() async => _liste(await _client.rpc('mes_taches_serveuse'))
          .map(TacheModel.fromMap)
          .toList());

  @override
  Future<void> creerTache({
    required String title,
    String? description,
    String? assignedToUserId,
    required DateTime executionTime,
    String recurrence = 'none',
  }) =>
      executerRequete(() => _client.rpc('creer_tache', params: {
            'p_title': title,
            'p_description': description,
            'p_assigned_to': assignedToUserId,
            'p_execution_time': executionTime.toIso8601String(),
            'p_recurrence': recurrence,
          }));

  @override
  Future<void> demarrerTache(String id) => executerRequete(
      () => _client.rpc('demarrer_tache', params: {'p_tache_id': id}));

  @override
  Future<void> terminerTache(String id) => executerRequete(
      () => _client.rpc('terminer_tache', params: {'p_tache_id': id}));

  @override
  Future<void> supprimerTache(String id) => executerRequete(
      () => _client.rpc('supprimer_tache', params: {'p_tache_id': id}));

  @override
  Stream<EvenementTempsReel> suivreChangements(String restaurantId) =>
      suivreTableEtablissement(_client, restaurantId, table: 'scheduled_tasks');
}

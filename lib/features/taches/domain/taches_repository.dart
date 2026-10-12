import '../../../shared/domain/evenement_temps_reel.dart';
import 'tache_programmee.dart';

abstract interface class TachesRepository {
  /// Manager : toutes les tâches du restaurant (dernières 24 h + futures).
  Future<List<TacheProgrammee>> listerTachesManager();

  /// Serveuse : tâches en attente (utilisé par CoucheTaches pour les alertes).
  Future<List<TacheProgrammee>> mesTachesActives();

  /// Serveuse : toutes ses tâches des 7 derniers jours + futures (panel de suivi).
  Future<List<TacheProgrammee>> mesTachesServeuse();

  Future<void> creerTache({
    required String title,
    String? description,
    String? assignedToUserId,
    required DateTime executionTime,
    String recurrence = 'none',
  });

  Future<void> demarrerTache(String id);

  Future<void> terminerTache(String id);

  Future<void> supprimerTache(String id);

  /// Signale chaque modification de la table scheduled_tasks (Supabase Realtime).
  Stream<EvenementTempsReel> suivreChangements(String restaurantId);
}

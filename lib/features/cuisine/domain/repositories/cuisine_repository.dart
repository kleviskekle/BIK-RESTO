import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';

import '../entities/commande_cuisine.dart';

export 'package:resto_manager/shared/domain/evenement_temps_reel.dart';

class Activite {
  const Activite(this.id, this.nom);

  final String id;
  final String nom;
}

/// Toutes les méthodes (hors flux) lèvent une `Failure` en cas d'erreur.
abstract interface class CuisineRepository {
  /// Commandes non clôturées (dernières 24 h), limitées au poste du cuisinier.
  Future<TableauCuisine> listerCommandes();

  /// Commandes du jour terminées pour ce poste (lecture seule), la plus récente d'abord.
  Future<List<CommandeCuisine>> listerHistorique();

  Future<List<Activite>> listerActivites();

  /// Applique [statut] aux lignes [lignes] (null = toutes).
  Future<void> changerStatutLignes(String commandeId, StatutCuisine statut, [List<String>? lignes]);

  Future<void> marquerServie(String commandeId);

  /// Signale chaque modification d'une commande de l'établissement.
  Stream<EvenementTempsReel> suivreChangements(String restaurantId);

  /// Postes (activités) affichés sur cet appareil ; vide = tous.
  Set<String> postesAppareil();

  Future<void> definirPostesAppareil(Set<String> activites);
}

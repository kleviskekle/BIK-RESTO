import '../entities/admin_entities.dart';

/// Vue consolidée : [restaurantId] null = tous les établissements.
/// Toutes les méthodes lèvent une `Failure` en cas d'erreur.
abstract interface class AdminRepository {
  Future<List<Etablissement>> etablissements();

  Future<Performance> performance(String? restaurantId, int jours);

  /// Performance sur une plage de dates explicite. Si [debutComp]/[finComp]
  /// sont null, la période précédente équivalente est calculée automatiquement.
  Future<Performance> performancePlage(
    String? restaurantId,
    DateTime debut,
    DateTime fin, {
    DateTime? debutComp,
    DateTime? finComp,
  });

  Future<Previsions> previsions(String? restaurantId);

  Future<List<Charge>> charges(String? restaurantId);

  /// Crée (id null) ou modifie une charge.
  Future<void> enregistrerCharge(Charge charge);

  Future<void> payerCharge(String id);

  Future<void> supprimerCharge(String id);

  /// Reconduit loyers et salaires au prochain 5 du mois. Renvoie le nombre créé.
  Future<int> reconduireCharges(String? restaurantId);

  Future<PlanEpargne> planEpargne(String? restaurantId, int taux);

  Future<void> enregistrerEpargne(String restaurantId, int montant, String? motif);

  /// Crée un nouveau restaurant. Renvoie son UUID.
  Future<String> creerRestaurant(String nom, {String? telephone, String? adresse});

  /// Archive (désactive) un restaurant sans le supprimer.
  Future<void> archiverRestaurant(String id);

  /// Réactive un restaurant archivé.
  Future<void> restaurerRestaurant(String id);

  /// Supprime définitivement un restaurant (bloqué s'il a des employés).
  Future<void> supprimerRestaurant(String id);

  /// Exporte en JSON toutes les commandes + lignes des [jours] derniers jours.
  Future<Map<String, dynamic>> archiverCommandes({String? restaurantId, int jours = 2});

  /// Supprime DÉFINITIVEMENT tout l'historique des commandes d'un restaurant.
  Future<Map<String, dynamic>> supprimerHistorique(String restaurantId);
}

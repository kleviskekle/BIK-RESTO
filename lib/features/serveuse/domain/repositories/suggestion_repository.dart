import '../entities/suggestion.dart';
import '../entities/wallet.dart';

abstract interface class SuggestionRepository {
  /// Calcule la meilleure suggestion pour les produits actuellement dans le panier.
  /// Renvoie null si aucune suggestion pertinente n'est disponible.
  Future<SuggestionProduit?> suggererProduit(List<String> produitIds);

  /// Enregistre qu'un article a été ajouté via suggestion (appeler après creer_commande).
  /// Idempotent : un doublon est ignoré silencieusement.
  Future<void> enregistrerSuggestion({
    required String commandeId,
    required String produitId,
    String? regleId,
    required double commissionPercent,
    required int commissionMontantFcfa,
  });

  /// Crédite les commissions dues pour une commande encaissée/servie.
  /// Idempotent : sans effet si déjà crédité ou commande pas encore payée.
  Future<void> crediterCommissions(String commandeId);

  /// Renvoie le solde actuel et les 20 dernières transactions de l'employé connecté.
  Future<WalletSolde> monWallet();

  /// Enregistre un événement de suggestion (affiche / refuse) pour le scoring.
  /// Appelé en fire-and-forget ; les erreurs ne bloquent pas le flux principal.
  Future<void> enregistrerEvenement({
    required String type,
    required String produitId,
    String? regleId,
  });
}

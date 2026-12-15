import '../entities/menu_du_moment.dart';
import '../entities/suggestion.dart';
import '../entities/wallet.dart';

abstract interface class SuggestionRepository {
  /// Calcule la meilleure suggestion pour le panier ([produitIds], dernier =
  /// article qui vient d'être ajouté). [commandeId] = id du panier, utilisé
  /// pour l'A/B test (groupe témoin sans suggestion).
  Future<ResultatMoteurSuggestion> suggererProduit(List<String> produitIds, {String? commandeId});

  /// Enregistre les suggestions acceptées après creer_commande (idempotent).
  /// Le serveur recalcule les commissions (plafonnées par la marge).
  Future<void> enregistrerSuggestions({
    required String commandeId,
    required List<SuggestionAcceptee> acceptees,
  });

  /// Crédit manuel idempotent ; sans effet si la commande n'est pas encaissée.
  Future<void> crediterCommissions(String commandeId);

  /// Menus du moment (écran Top) : plats très vendus + meilleur combo.
  Future<List<MenuDuMoment>> menusDuMoment();

  /// Solde, compteur du jour, en attente, objectif, 20 dernières transactions.
  Future<WalletSolde> monWallet();

  /// Événement de suggestion (affiche / refuse / accepte) pour l'apprentissage.
  /// Appelé en fire-and-forget ; les erreurs ne bloquent pas le flux principal.
  Future<void> enregistrerEvenement({
    required String type,
    required String produitId,
    String? regleId,
    String? declencheurId,
    String? commandeId,
    bool estCombo = false,
  });
}

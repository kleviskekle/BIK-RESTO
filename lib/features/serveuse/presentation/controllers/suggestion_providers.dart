import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../domain/entities/suggestion.dart';
import '../../domain/entities/wallet.dart';

// ---------------------------------------------------------------------------
// Trigger suggéré : IDs des produits pour lesquels calculer une suggestion.
// Mis à jour par PanierController.ajouter() (Prompt 2).
// Vide = aucun calcul en cours.
// ---------------------------------------------------------------------------

final suggestionTriggerProvider = StateProvider.autoDispose<List<String>>(
  (ref) => const [],
);

// ---------------------------------------------------------------------------
// Produits récemment refusés par la serveuse (anti-spam suggestionProvider).
// Effacé à la réinitialisation du panier ou à la déconnexion (autoDispose).
// ---------------------------------------------------------------------------

final suggestionsRefuseesProvider =
    StateProvider.autoDispose<Set<String>>((ref) => const {});

// ---------------------------------------------------------------------------
// Anti-spam "une fois par commande" : true = la popup peut encore s'afficher
// pour cette commande. Passé à false dès l'ouverture du popup ; remis à true
// par PanierController.vider() quand la serveuse démarre une nouvelle commande.
// ---------------------------------------------------------------------------

final suggestionAutoriseeProvider =
    StateProvider.autoDispose<bool>((ref) => true);

// ---------------------------------------------------------------------------
// Compteur de vues par produit sur la session (rotation anti-lassitude).
// Un produit vu ≥ 3 fois sans être acheté est exclu des suggestions suivantes.
// Non remis à zéro entre les commandes ; effacé uniquement à la déconnexion.
// ---------------------------------------------------------------------------

final suggestionsVuesCountProvider =
    StateProvider.autoDispose<Map<String, int>>((ref) => const {});

// ---------------------------------------------------------------------------
// Meilleure suggestion pour le panier actuel.
// Recalculée dès que suggestionTriggerProvider change.
// Filtre : déjà au panier | refusés | vus ≥ 3 fois sans achat.
// ---------------------------------------------------------------------------

final suggestionProvider =
    FutureProvider.autoDispose<SuggestionProduit?>((ref) async {
  final ids = ref.watch(suggestionTriggerProvider);
  if (ids.isEmpty) return null;
  final refusees = ref.watch(suggestionsRefuseesProvider);
  // ref.read (pas watch) : évite de relancer le fetch quand le compteur change
  final vuesCount = ref.read(suggestionsVuesCountProvider);
  final suggestion =
      await ref.read(suggestionRepositoryProvider).suggererProduit(ids);
  if (suggestion == null) return null;
  if (ids.contains(suggestion.produitId)) return null;
  if (refusees.contains(suggestion.produitId)) return null;
  if ((vuesCount[suggestion.produitId] ?? 0) >= 3) return null; // rotation
  return suggestion;
});

// ---------------------------------------------------------------------------
// Suggestions acceptées par la serveuse en attente d'enregistrement.
// Effacées après chaque envoi de commande réussi.
// ---------------------------------------------------------------------------

final suggestionsAccepteesProvider =
    StateProvider.autoDispose<List<SuggestionAcceptee>>(
  (ref) => const [],
);

// ---------------------------------------------------------------------------
// Wallet de l'employé connecté.
// Invalidé après crediterCommissions().
// ---------------------------------------------------------------------------

final walletProvider = FutureProvider.autoDispose<WalletSolde>(
  (ref) => ref.read(suggestionRepositoryProvider).monWallet(),
);

// ---------------------------------------------------------------------------
// Actions : encapsule les mutations liées aux suggestions et au wallet.
// ---------------------------------------------------------------------------

final actionsSuggestionProvider = Provider.autoDispose<ActionsSuggestion>(
  (ref) => ActionsSuggestion(ref),
);

class ActionsSuggestion {
  ActionsSuggestion(this._ref);

  final Ref _ref;

  /// Mémorise une suggestion acceptée (avant l'envoi de la commande).
  void accepter(SuggestionAcceptee s) {
    final liste = [..._ref.read(suggestionsAccepteesProvider), s];
    _ref.read(suggestionsAccepteesProvider.notifier).state = liste;
  }

  /// Vide les suggestions acceptées et le trigger.
  void reinitialiser() {
    _ref.read(suggestionsAccepteesProvider.notifier).state = const [];
    _ref.read(suggestionTriggerProvider.notifier).state = const [];
  }

  /// Appelé après creer_commande réussi : enregistre chaque suggestion acceptée.
  Future<void> enregistrerApresCommande(String commandeId) async {
    final repo = _ref.read(suggestionRepositoryProvider);
    final acceptees = _ref.read(suggestionsAccepteesProvider);
    for (final s in acceptees) {
      await repo.enregistrerSuggestion(
        commandeId: commandeId,
        produitId: s.produitId,
        regleId: s.regleId,
        commissionPercent: s.commissionPercent,
        commissionMontantFcfa: s.commissionMontantFcfa,
      );
    }
    reinitialiser();
  }

  /// Appelé après encaissement confirmé : crédite les commissions et rafraîchit le wallet.
  Future<void> crediterEtRafraichir(String commandeId) async {
    await _ref
        .read(suggestionRepositoryProvider)
        .crediterCommissions(commandeId);
    _ref.invalidate(walletProvider);
  }

  /// Enregistre un événement de suggestion (fire-and-forget, erreurs ignorées).
  void enregistrerEvenement({
    required String type,
    required String produitId,
    String? regleId,
  }) {
    _ref.read(suggestionRepositoryProvider).enregistrerEvenement(
          type: type,
          produitId: produitId,
          regleId: regleId,
        );
    // Pas de await : ne doit pas bloquer le flux principal.
  }
}

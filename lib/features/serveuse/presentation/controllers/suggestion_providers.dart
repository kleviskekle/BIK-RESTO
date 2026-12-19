import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../domain/entities/commande.dart';
import '../../domain/entities/menu_du_moment.dart';
import '../../domain/entities/panier.dart';
import '../../domain/entities/suggestion.dart';
import '../../domain/entities/wallet.dart';
import 'prise_commande_providers.dart';

// ---------------------------------------------------------------------------
// Trigger : IDs des produits du panier (le DERNIER = article qui vient d'être
// ajouté, utilisé comme déclencheur pour l'apprentissage par paire).
// Mis à jour par PanierController.ajouter(). Vide = aucun calcul en cours.
// ---------------------------------------------------------------------------

final suggestionTriggerProvider = StateProvider.autoDispose<List<String>>(
  (ref) => const [],
);

// ---------------------------------------------------------------------------
// Produits refusés pendant la session (anti-spam immédiat, côté client).
// La pénalité durable par contexte est gérée par le serveur.
// ---------------------------------------------------------------------------

final suggestionsRefuseesProvider =
    StateProvider.autoDispose<Set<String>>((ref) => const {});

// ---------------------------------------------------------------------------
// Anti-spam « une fois par commande » : true = la popup peut encore s'afficher
// pour cette commande. Passé à false dès l'ouverture du popup (ou si la
// commande tombe dans le groupe témoin A/B) ; remis à true par
// PanierController.vider().
// ---------------------------------------------------------------------------

final suggestionAutoriseeProvider =
    StateProvider.autoDispose<bool>((ref) => true);

// ---------------------------------------------------------------------------
// Compteur de vues par produit sur la session (rotation anti-lassitude).
// Un produit vu ≥ 3 fois sans être acheté est exclu des suggestions suivantes.
// ---------------------------------------------------------------------------

final suggestionsVuesCountProvider =
    StateProvider.autoDispose<Map<String, int>>((ref) => const {});

// ---------------------------------------------------------------------------
// Meilleure suggestion pour le panier actuel.
// ---------------------------------------------------------------------------

final suggestionProvider =
    FutureProvider.autoDispose<SuggestionProduit?>((ref) async {
  final ids = ref.watch(suggestionTriggerProvider);
  if (ids.isEmpty) return null;
  final refusees = ref.watch(suggestionsRefuseesProvider);
  // ref.read (pas watch) : évite de relancer le fetch quand ces états changent
  final vuesCount = ref.read(suggestionsVuesCountProvider);
  final commandeId = ref.read(panierProvider).idCommande;
  final resultat = await ref
      .read(suggestionRepositoryProvider)
      .suggererProduit(ids, commandeId: commandeId);
  if (resultat.groupeControle) {
    // A/B test : cette commande sert de témoin, plus aucun appel pour elle.
    ref.read(suggestionAutoriseeProvider.notifier).state = false;
    return null;
  }
  final suggestion = resultat.suggestion;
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
// Wallet de l'employé connecté — compteur « temps réel » : recalculé quand
// l'état de ses commandes change (flux temps réel des commandes : un
// encaissement crédite la commission côté serveur) + filet toutes les 60 s.
// ---------------------------------------------------------------------------

/// Menus du moment de l'écran Top.
final menusDuMomentProvider = FutureProvider.autoDispose<List<MenuDuMoment>>(
  (ref) => ref.watch(suggestionRepositoryProvider).menusDuMoment(),
);

final walletProvider = FutureProvider.autoDispose<WalletSolde>((ref) {
  ref.watch(mesCommandesProvider.select((e) => signatureCommandes(e.valueOrNull)));
  final minuterie = Timer(const Duration(seconds: 60), ref.invalidateSelf);
  ref.onDispose(minuterie.cancel);
  return ref.read(suggestionRepositoryProvider).monWallet();
});

/// Empreinte « id:statut » des commandes de l'employé : change à chaque envoi,
/// encaissement ou annulation (sert à rafraîchir wallet et pourboire).
String signatureCommandes(List<CommandeResume>? commandes) {
  if (commandes == null) return '';
  final buf = StringBuffer();
  for (final c in commandes) {
    buf
      ..write(c.id)
      ..write(':')
      ..write(c.statut.name)
      ..write(';');
  }
  return buf.toString();
}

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

  /// Appelé après creer_commande réussi : enregistre les suggestions acceptées
  /// encore présentes dans [panier] (un article retiré avant l'envoi n'ouvre
  /// pas de commission). Un combiné incomplet perd sa remise et sa commission
  /// combo (ses articles restants comptent comme articles seuls).
  ///
  /// Ne lève jamais : la commande est déjà créée, un échec ici ne doit pas
  /// bloquer la serveuse (une nouvelle tentative est faite une fois).
  Future<void> enregistrerApresCommande(String commandeId, {required Panier panier}) async {
    final acceptees = _ref.read(suggestionsAccepteesProvider);
    final combosComplets = {for (final c in panier.combosComplets) c.groupe};
    final items = [
      for (final s in acceptees)
        if (panier.quantiteDe(s.produitId) > 0)
          s.comboGroupe == null || combosComplets.contains(s.comboGroupe) ? s : s.sansCombo(),
    ];
    final repo = _ref.read(suggestionRepositoryProvider);
    for (var essai = 0; essai < 2 && items.isNotEmpty; essai++) {
      try {
        await repo.enregistrerSuggestions(commandeId: commandeId, acceptees: items);
        break;
      } catch (e) {
        debugPrint('enregistrerSuggestions (essai ${essai + 1}) : $e');
      }
    }
    reinitialiser();
    _ref.invalidate(walletProvider);
  }

  /// Rafraîchit le wallet (le crédit est fait par le serveur à l'encaissement).
  Future<void> crediterEtRafraichir(String commandeId) async {
    try {
      await _ref.read(suggestionRepositoryProvider).crediterCommissions(commandeId);
    } catch (e) {
      debugPrint('crediterCommissions : $e');
    }
    _ref.invalidate(walletProvider);
  }

  /// Enregistre un événement de suggestion (fire-and-forget, erreurs ignorées).
  void enregistrerEvenement({
    required String type,
    required String produitId,
    String? regleId,
    String? declencheurId,
    String? commandeId,
    bool estCombo = false,
  }) {
    _ref
        .read(suggestionRepositoryProvider)
        .enregistrerEvenement(
          type: type,
          produitId: produitId,
          regleId: regleId,
          declencheurId: declencheurId,
          commandeId: commandeId,
          estCombo: estCombo,
        )
        .catchError((Object e) => debugPrint('enregistrerEvenement : $e'));
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';

import '../../../../core/di/providers.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/commande.dart';
import '../../domain/entities/panier.dart';
import '../../domain/entities/produit.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';
import 'suggestion_providers.dart';

const _uuid = Uuid();

/// Carte de l'établissement. Libérée à la déconnexion (autoDispose).
final produitsProvider = FutureProvider.autoDispose<List<Produit>>(
  (ref) => ref.watch(commandeRepositoryProvider).listerProduits(),
);

/// Commandes du jour de l'employé (rafraîchies par [synchroServeuseProvider]).
final mesCommandesProvider = FutureProvider.autoDispose<List<CommandeResume>>(
  (ref) => ref.watch(commandeRepositoryProvider).mesCommandesDuJour(),
);

/// Compteur « Mes ventes du jour », dérivé de ses commandes.
final mesVentesProvider = Provider.autoDispose<MesVentes?>((ref) {
  final commandes = ref.watch(mesCommandesProvider).valueOrNull;
  return commandes == null ? null : MesVentes.depuis(commandes);
});

/// À surveiller par l'écran : temps réel sur ses commandes (envoi, passage en
/// cuisine, encaissement par le manager) + actualisation de secours / 30 s.
final synchroServeuseProvider = Provider.autoDispose<void>((ref) {
  Timer? differe;
  void bientot() {
    differe?.cancel();
    differe = Timer(const Duration(milliseconds: 300), () => ref.invalidate(mesCommandesProvider));
  }

  // watch : l'abonnement se crée dès que la session est chargée.
  final restaurantId = ref.watch(sessionControllerProvider.select((s) {
    final etat = s.valueOrNull;
    return etat is EmployeConnecte ? etat.restaurant.id : null;
  }));
  if (restaurantId != null) {
    final abonnement = ref.read(commandeRepositoryProvider).suivreMesCommandes(restaurantId).listen((e) {
      if (e != EvenementTempsReel.deconnecte) bientot();
    });
    ref.onDispose(abonnement.cancel);
  }

  final secours = Timer.periodic(const Duration(seconds: 30), (_) => ref.invalidate(mesCommandesProvider));
  ref.onDispose(() {
    secours.cancel();
    differe?.cancel();
  });
});

/// Panier en cours. autoDispose : il est vidé quand l'employé se déconnecte.
final panierProvider = NotifierProvider.autoDispose<PanierController, Panier>(
  PanierController.new,
);

class PanierController extends AutoDisposeNotifier<Panier> {
  @override
  Panier build() => Panier(idCommande: _uuid.v4());

  /// Ajoute un produit et déclenche le calcul de suggestion connexe.
  /// La suggestion ne se déclenche qu'une seule fois par commande.
  void ajouter(Produit produit) {
    state = state.ajouter(produit);
    if (ref.read(suggestionAutoriseeProvider)) {
      final ids = state.lignes.map((l) => l.produit.id).toList();
      ref.read(suggestionTriggerProvider.notifier).state = ids;
    }
  }

  /// Ajoute un produit suggéré sans déclencher de nouvelle suggestion
  /// (évite la cascade de popups après acceptation).
  void ajouterSuggere(Produit produit) {
    state = state.ajouter(produit);
  }

  void retirer(String produitId) => state = state.retirer(produitId);

  void supprimerLigne(String produitId) => state = state.supprimerLigne(produitId);

  void changerType(TypeCommande type) => state = state.avecType(type);

  void vider() {
    state = state.suivant(_uuid.v4());
    ref.read(suggestionTriggerProvider.notifier).state = const [];
    // Réautorise la suggestion pour la prochaine commande
    ref.read(suggestionAutoriseeProvider.notifier).state = true;
  }

  /// Envoie la commande puis prépare un panier vide. En cas d'échec, le
  /// panier (et son identifiant) est conservé pour pouvoir renvoyer.
  /// [modePaiement] : vente directe du brochettier (payée immédiatement).
  Future<CommandeCreee> envoyer({ModePaiement? modePaiement}) async {
    final panier = state;
    final creee = await ref.read(commandeRepositoryProvider).envoyerCommande(panier, modePaiement: modePaiement);
    if (state.idCommande == panier.idCommande) {
      state = panier.suivant(_uuid.v4());
    }
    ref.invalidate(produitsProvider);
    ref.invalidate(mesCommandesProvider);
    return creee;
  }

}

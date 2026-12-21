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

/// Fenêtre temporelle pour l'affichage des commandes.
/// 0 = depuis minuit local, sinon fenêtre glissante en heures.
enum FenetreCommandes {
  h48(libelle: '48h', heures: 48),
  aujourdhui(libelle: "Auj.", heures: 0),
  h72(libelle: '72h', heures: 72),
  j7(libelle: '7j', heures: 168);

  const FenetreCommandes({required this.libelle, required this.heures});
  final String libelle;
  final int heures;

  String get titreVentes => switch (this) {
        FenetreCommandes.h48 => 'Mes ventes (48h)',
        FenetreCommandes.aujourdhui => 'Mes ventes du jour',
        FenetreCommandes.h72 => 'Mes ventes (72h)',
        FenetreCommandes.j7 => 'Mes ventes (7j)',
      };

  String get messagevide => switch (this) {
        FenetreCommandes.aujourdhui => "Aucune commande aujourd'hui.",
        _ => 'Aucune commande sur cette période.',
      };
}

/// Période sélectionnée par la serveuse — persist le temps de la session.
final fenetreCommandesProvider = StateProvider<FenetreCommandes>(
  (ref) => FenetreCommandes.h48,
);

/// Commandes de la fenêtre active (rafraîchies par [synchroServeuseProvider]).
final mesCommandesProvider = FutureProvider.autoDispose<List<CommandeResume>>(
  (ref) {
    final heures = ref.watch(fenetreCommandesProvider).heures;
    return ref.watch(commandeRepositoryProvider).mesCommandesDuJour(heures: heures);
  },
);

/// Compteur « Mes ventes », dérivé de ses commandes.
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

  /// Ajoute un produit au panier. Le Menu Top ne se déclenche plus ici :
  /// la proposition arrive une seule fois, quand la serveuse valide la
  /// commande (voir PriseCommandePage), pour ne pas la couper pendant
  /// qu'elle tape ce que le client a déjà demandé.
  void ajouter(Produit produit) {
    state = state.ajouter(produit);
    _dernierAjoute = produit.id;
  }

  /// Dernier produit ajouté à la main : déclencheur du Menu Top à la validation.
  String? _dernierAjoute;

  /// Produits du panier, le dernier ajouté à la main en dernier (déclencheur).
  List<String> idsPourSuggestion() {
    final ids = [for (final l in state.lignes) l.produit.id];
    final d = _dernierAjoute;
    if (d != null && ids.remove(d)) ids.add(d);
    return ids;
  }

  /// Mémorise un combiné accepté (remise appliquée tant qu'il est complet).
  void ajouterCombo(ComboPanier combo) => state = state.avecCombo(combo);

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
    _dernierAjoute = null;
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
      // Nouvelle commande : le Menu Top peut de nouveau proposer un article
      // (sans cela, une seule proposition possible tant que l'écran restait ouvert).
      _dernierAjoute = null;
      ref.read(suggestionAutoriseeProvider.notifier).state = true;
    }
    ref.invalidate(produitsProvider);
    ref.invalidate(mesCommandesProvider);
    return creee;
  }

}

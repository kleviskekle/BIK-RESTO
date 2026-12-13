import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';

import '../entities/commande.dart';
import '../entities/panier.dart';
import '../entities/produit.dart';

/// Toutes les méthodes lèvent une `Failure` en cas d'erreur.
abstract interface class CommandeRepository {
  /// Produits en vente dans l'établissement de l'employé connecté.
  Future<List<Produit>> listerProduits();

  /// Envoie la commande en cuisine. Les prix sont recalculés par le serveur.
  /// [modePaiement] : vente directe du brochettier (enregistrée payée d'office
  /// par le serveur, sans passage en préparation) ; ignoré pour les autres rôles.
  Future<CommandeCreee> envoyerCommande(Panier panier, {ModePaiement? modePaiement});

  Future<List<CommandeResume>> mesCommandesDuJour({int heures = 48});

  /// La serveuse confirme avoir récupéré une commande prête : le montant est
  /// en même temps enregistré comme encaissé (fonds reçus, [mode]).
  Future<void> confirmerRecuperation(String commandeId, ModePaiement mode);

  /// Encaisse une de ses commandes (fonds perçus par l'employé connecté).
  Future<void> encaisserCommande(String commandeId, ModePaiement mode);

  /// Signale chaque modification de ses commandes (envoi, cuisine, encaissement).
  Stream<EvenementTempsReel> suivreMesCommandes(String restaurantId);

  /// La serveuse déclare remettre les fonds d'une commande encaissée au manager.
  Future<void> demanderRemiseCaisse(String commandeId, int montant);
}

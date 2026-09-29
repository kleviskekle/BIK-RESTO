import 'dart:typed_data';

import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';

import '../entities/analyses.dart';
import '../entities/arrete_caisse.dart';
import '../entities/catalogue_entities.dart';
import '../entities/manager_entities.dart';

/// Toutes les méthodes lèvent une `Failure` en cas d'erreur.
abstract interface class ManagerRepository {
  Future<TableauBord> tableauBord();

  /// Commandes du jour + toutes celles non encaissées.
  Future<List<CommandeManager>> commandes();

  Future<void> encaisser(String commandeId, ModePaiement mode);

  Future<void> annuler(String commandeId, String motif);

  /// Remplace le contenu de la commande : produitId -> quantité.
  Future<void> modifier(String commandeId, Map<String, int> quantites);

  Future<List<SessionCaisse>> sessionsCaisse();

  Future<ResultatCloture> cloturer(String sessionId, int montantReel);

  /// Catégories et articles (non archivés), toutes catégories confondues.
  Future<List<ActiviteCatalogue>> catalogue();

  /// Crée (id null) ou modifie un article.
  Future<void> enregistrerArticle(ArticleCatalogue article);

  /// Envoie une image dans le stockage Supabase (bucket « produits ») et
  /// renvoie son URL publique.
  Future<String> televerserImage(Uint8List octets, String extension);

  /// Supprime l'article, ou l'archive s'il a déjà été vendu.
  /// Renvoie true s'il a été archivé.
  Future<bool> supprimerArticle(String id);

  /// Comptes de l'établissement (gestion des utilisateurs).
  Future<List<MembrePersonnel>> personnel();

  /// Crée (fiche.id null) ou modifie un employé.
  Future<void> enregistrerUtilisateur(FicheUtilisateur fiche);

  /// Nouveau PIN : l'employé est déconnecté et son compte débloqué.
  Future<void> reinitialiserPin(String utilisateurId, String pin);

  /// Désactivation (déconnexion immédiate) ou réactivation.
  Future<void> definirActif(String utilisateurId, bool actif);

  /// Bilan du jour d'un poste de préparation ('grill' = Brochettes).
  Future<BilanPoste> bilanPoste(String poste);

  /// Encaissé / à encaisser / en cours par serveuse, toutes catégories.
  Future<List<SyntheseServeuse>> syntheseServeuses();

  /// Délai « prête » -> « récupérée » du jour, et commandes en attente de récupération.
  Future<ReactiviteService> reactivite();

  /// Arrêté de caisse : encaissements par agent depuis le dernier arrêté.
  Future<ArreteEnCours> arreteEnCours();

  /// Clôture : espèces comptées par agent (agentId -> montant). Renvoie le rapport.
  Future<ArreteCaisse> cloturerArrete(Map<String, int> comptages);

  /// 30 derniers arrêtés clôturés.
  Future<List<ArreteCaisse>> historiqueArretes();

  /// Module Analyses : commandes créées entre [debut] (inclus) et [fin] (exclue).
  Future<Analyses> analyses(DateTime debut, DateTime fin);

  /// Signale chaque modification d'une commande de l'établissement.
  Stream<EvenementTempsReel> suivreChangements(String restaurantId);
}

import 'dart:typed_data';

import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';

import '../entities/achats_entities.dart';
import '../entities/alertes_entities.dart';
import '../entities/analyses.dart';
import '../entities/arrete_caisse.dart';
import '../entities/benefices_entities.dart';
import '../entities/catalogue_entities.dart';
import '../entities/charges_fixes_entities.dart';
import '../entities/manager_entities.dart';
import '../entities/rapport_entities.dart';
import '../entities/suggestion_manager_entities.dart';
import '../entities/ventes_entities.dart';

/// Toutes les méthodes lèvent une `Failure` en cas d'erreur.
abstract interface class ManagerRepository {
  Future<TableauBord> tableauBord({String? restaurantId});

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

  /// Crée (id null) ou modifie une catégorie. Renvoie son id.
  Future<String> enregistrerActivite(FicheActivite fiche);

  /// Supprime une catégorie (refus si des produits actifs y sont rattachés).
  Future<void> supprimerActivite(String id);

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

  /// Marque une commande comme imprimée sur le poste Manager.
  /// Idempotente : ne met à jour que si pas encore imprimée.
  /// Retourne l'horodatage effectif de l'impression.
  Future<DateTime> marquerImprimee(String commandeId);

  /// Signale chaque modification d'une commande de l'établissement.
  Stream<EvenementTempsReel> suivreChangements(String restaurantId);

  // --- Module Achats ---

  Future<List<CatalogueAchat>> cataloguesAchats();

  Future<List<CategorieAchat>> categoriesAchats();

  Future<void> enregistrerAchat({
    required String categorieId,
    required int montant,
    String? note,
    required DateTime acheteLe,
  });

  Future<void> supprimerAchat(String id);

  Future<List<Achat>> listerAchatsAnnee();

  Future<CategorieAchat> enregistrerCategorieAchat({
    required String nom,
    required String emoji,
  });

  Future<void> modifierCategorieAchat({
    required String id,
    required String nom,
    required String emoji,
  });

  Future<List<SuppressionAchat>> listeSuppressionsAchats();

  Future<void> lierCategorieAuCatalogue({
    required String categorieId,
    String? catalogueId,
  });

  Future<void> enregistrerCatalogueAchat({
    required String nom,
    required String emoji,
  });

  // --- Module Charges Fixes ---

  Future<StatsChargesFixes> statsChargesFixes();

  Future<void> enregistrerChargeFixe({
    String? id,
    required String libelle,
    required int montantMensuel,
    required int ordrePriorite,
  });

  Future<void> supprimerChargeFixe(String id);

  // --- Module Bénéfices & Marges ---

  /// Bénéfices par produit et par catégorie sur la période [debut, fin[.
  Future<AnalyseBenefices> analyseBenefices(DateTime debut, DateTime fin);

  /// Totaux financiers (bénéfices + achats) pour jour / mois / année en cours.
  Future<TotauxFinanciers> statsFinancieresPeriodes({String? restaurantId});

  // --- Module Rapport mensuel ---

  /// Rapport financier complet pour [annee]/[mois] : CA, achats, charges, bénéfice.
  Future<RapportMensuel> rapportMensuel(int annee, int mois, {String? restaurantId});

  /// Rapport pour n'importe quelle plage de dates (hebdomadaire, etc.).
  Future<RapportPeriode> rapportPeriode(DateTime debut, DateTime fin, {String? restaurantId});

  /// Tendances CA / achats / bénéfice sur les 30 derniers jours (un point par jour).
  Future<List<PointTendance>> tendances30j({String? restaurantId});

  // --- Multi-restaurant ---

  /// Établissements accessibles par cet utilisateur (le sien + accès accordés).
  Future<List<Restaurant>> restaurantsAccessibles();

  // --- Alertes automatiques ---

  /// Seuils d'alerte configurés pour cet établissement.
  Future<SeuilsAlertes> mesSeuils();

  /// Enregistre les seuils d'alerte (crée ou met à jour).
  Future<void> enregistrerSeuils(SeuilsAlertes seuils);

  // --- Remise de caisse ---

  /// Valide la réception des fonds d'une commande envoyée par la serveuse.
  Future<void> validerRemiseCaisse(String commandeId);

  /// Refuse la remise (fonds non reçus ou erreur).
  Future<void> refuserRemiseCaisse(String commandeId);

  /// Liste des 200 dernières remises de l'établissement (vue Manager).
  Future<List<RemiseCaisseManager>> listeRemisesCaisse();

  // --- Module Ventes ---

  /// Historique agrégé par [granularite] ('jour'|'semaine'|'mois'|'trimestre'|'annee').
  /// [annee] null → année courante. Pour 'annee', retourne 5 ans glissants.
  Future<List<PeriodeVentes>> ventesHistorique(String granularite, {int? annee});

  // --- Module Suggestions ---

  Future<List<SuggestionRegle>> listerSuggestionRegles();

  Future<String> enregistrerSuggestionRegle(FicheSuggestionRegle fiche);

  Future<void> supprimerSuggestionRegle(String id);

  Future<StatsSuggestions> statsSuggestions();

  /// Produits classés par taux de conversion, commission ou volume (30 j).
  /// [critere] : 'conversion' | 'commission' | 'ventes'
  Future<List<TopProduitSuggestion>> topProduitsSuggestions({String critere = 'conversion'});
}

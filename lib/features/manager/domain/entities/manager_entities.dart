import 'package:equatable/equatable.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/remise_caisse_statut.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

/// Montant ventilé (par activité, mode de paiement ou serveuse).
class Ventilation extends Equatable {
  const Ventilation(this.libelle, this.montant, [this.nombre]);

  final String libelle;
  final int montant;
  final int? nombre;

  @override
  List<Object?> get props => [libelle, montant, nombre];
}

class TableauBord extends Equatable {
  const TableauBord({
    required this.caEncaisse,
    required this.nbEncaissees,
    required this.nbCommandes,
    required this.nbEnCuisine,
    required this.nbAnnulees,
    required this.montantAnnule,
    required this.nbAEncaisser,
    required this.montantAEncaisser,
    required this.totalAchatsJour,
    required this.parActivite,
    required this.parMode,
    required this.parServeuse,
  });

  final int caEncaisse;
  final int nbEncaissees;
  final int nbCommandes;
  final int nbEnCuisine;
  final int nbAnnulees;
  final int montantAnnule;
  final int nbAEncaisser;
  final int montantAEncaisser;
  final int totalAchatsJour;
  final List<Ventilation> parActivite;
  final List<Ventilation> parMode;
  final List<Ventilation> parServeuse;

  int get ticketMoyen => nbEncaissees == 0 ? 0 : (caEncaisse / nbEncaissees).round();

  /// Espèces encaissées aujourd'hui (cash uniquement).
  int get especesJour => parMode
      .where((m) => m.libelle == 'espece')
      .fold(0, (s, m) => s + m.montant);

  /// Solde estimé : espèces du jour moins les achats enregistrés aujourd'hui.
  int get soldeEspeces => especesJour - totalAchatsJour;

  @override
  List<Object?> get props => [
        caEncaisse,
        nbEncaissees,
        nbCommandes,
        nbEnCuisine,
        nbAnnulees,
        montantAnnule,
        nbAEncaisser,
        montantAEncaisser,
        totalAchatsJour,
        parActivite,
        parMode,
        parServeuse,
      ];
}

class LigneManager extends Equatable {
  const LigneManager({
    required this.produitId,
    required this.produit,
    required this.quantite,
    required this.prixUnitaire,
    this.activite,
    this.poste,
  });

  /// Catégorie de l'article et poste de préparation ('cuisine', 'grill', 'aucun').
  final String? activite;
  final String? poste;

  /// Routage : écran qui reçoit l'article.
  String get routage => switch (poste) {
        'cuisine' => 'Cuisine',
        'grill' => 'Brochettier',
        'aucun' => 'Vente directe comptoir',
        null => '—',
        final autre => autre,
      };

  final String produitId;
  final String produit;
  final int quantite;
  final int prixUnitaire;

  int get sousTotal => quantite * prixUnitaire;

  @override
  List<Object?> get props => [produitId, produit, quantite, prixUnitaire, activite, poste];
}

/// Filtres de la liste des commandes.
enum FiltreCommandes {
  aEncaisser('À encaisser'),
  enCuisine('En cuisine'),
  encaissees('Encaissées'),
  annulees('Annulées'),
  toutes('Toutes');

  const FiltreCommandes(this.libelle);

  final String libelle;
}

class CommandeManager extends Equatable {
  const CommandeManager({
    required this.id,
    required this.numero,
    required this.type,
    required this.numTable,
    required this.statut,
    required this.creeLe,
    required this.total,
    required this.modePaiement,
    required this.encaisseLe,
    required this.motifAnnulation,
    required this.serveuse,
    required this.lignes,
    this.preteLe,
    this.recupereeLe,
    this.emetteurRole,
    this.imprimeLe,
    this.remiseCaisseStatut,
    this.remiseCaisseLe,
  });

  /// Rôle de la personne qui a pris la commande (serveuse, brochettier...).
  final String? emetteurRole;

  /// Passage à « prête » (cuisine) puis récupération par la serveuse.
  final DateTime? preteLe;
  final DateTime? recupereeLe;

  /// Première impression du ticket sur le poste Manager (null = pas encore imprimé).
  final DateTime? imprimeLe;

  /// Remise de fonds à la caisse : null = pas encore demandée.
  final RemiseCaisseStatut? remiseCaisseStatut;
  final DateTime? remiseCaisseLe;

  bool get dejaImprime => imprimeLe != null;

  /// Délai entre « prête » et « récupérée » (réactivité du service).
  Duration? get delaiRecuperation =>
      preteLe != null && recupereeLe != null ? recupereeLe!.difference(preteLe!) : null;

  final String id;
  final int? numero;
  final TypeCommande type;
  final String? numTable;
  final StatutCommande statut;
  final DateTime creeLe;
  final int total;
  final ModePaiement? modePaiement;
  final DateTime? encaisseLe;
  final String? motifAnnulation;
  final String? serveuse;
  final List<LigneManager> lignes;

  bool get annulee => statut == StatutCommande.annulee;
  bool get encaissee => encaisseLe != null || statut == StatutCommande.payee;

  /// Encaissement, modification et annulation : seulement avant encaissement.
  bool get modifiable => !annulee && !encaissee;

  bool correspond(FiltreCommandes f) => switch (f) {
        FiltreCommandes.aEncaisser => modifiable,
        FiltreCommandes.enCuisine => statut.visibleEnCuisine && !annulee,
        FiltreCommandes.encaissees => encaissee && !annulee,
        FiltreCommandes.annulees => annulee,
        FiltreCommandes.toutes => true,
      };

  @override
  List<Object?> get props => [
        id,
        numero,
        type,
        numTable,
        statut,
        creeLe,
        total,
        modePaiement,
        encaisseLe,
        motifAnnulation,
        serveuse,
        lignes,
        imprimeLe,
        remiseCaisseStatut,
        remiseCaisseLe,
      ];
}

/// Enregistrement d'une remise de fonds : serveuse → caisse.
class RemiseCaisseManager extends Equatable {
  const RemiseCaisseManager({
    required this.id,
    required this.commandeId,
    this.numero,
    required this.serveuseNom,
    required this.montant,
    this.modePaiement,
    required this.statut,
    required this.createdAt,
    this.validatedAt,
  });

  final String id;
  final String commandeId;
  final int? numero;
  final String serveuseNom;
  final int montant;
  final String? modePaiement;
  final String statut; // 'en_attente' | 'accepte' | 'refuse'
  final DateTime createdAt;
  final DateTime? validatedAt;

  bool get enAttente => statut == 'en_attente';
  bool get accepte => statut == 'accepte';
  bool get refuse => statut == 'refuse';

  @override
  List<Object?> get props => [
        id, commandeId, numero, serveuseNom, montant, modePaiement,
        statut, createdAt, validatedAt,
      ];
}

class SessionCaisse extends Equatable {
  const SessionCaisse({
    required this.id,
    required this.ouverte,
    required this.serveuse,
    required this.manager,
    required this.ouverteLe,
    required this.fermeeLe,
    required this.nbCommandes,
    this.totalVentes = 0,
    this.totalEncaisse = 0,
    required this.especes,
    required this.carte,
    required this.mobileMoney,
    required this.nbNonEncaissees,
    required this.montantNonEncaisse,
    required this.totalTheorique,
    required this.totalReel,
    required this.ecart,
  });

  final String id;
  final bool ouverte;
  final String? serveuse;
  final String? manager;
  final DateTime ouverteLe;
  final DateTime? fermeeLe;
  final int nbCommandes;

  /// Ventes de la serveuse sur cette caisse (hors annulations).
  final int totalVentes;

  /// Dont encaissé, tous modes de paiement.
  final int totalEncaisse;

  /// Encaissé en espèces : ce que la serveuse doit remettre (théorique).
  final int especes;
  final int carte;
  final int mobileMoney;
  final int nbNonEncaissees;
  final int montantNonEncaisse;

  /// Valeurs figées à la clôture.
  final int totalTheorique;
  final int totalReel;
  final int ecart;

  bool get cloturable => ouverte && nbNonEncaissees == 0;

  /// Écart si l'on comptait [montantReel] maintenant (négatif = manquant).
  int ecartPour(int montantReel) => montantReel - especes;

  @override
  List<Object?> get props => [
        id,
        ouverte,
        serveuse,
        manager,
        ouverteLe,
        fermeeLe,
        nbCommandes,
        totalVentes,
        totalEncaisse,
        especes,
        carte,
        mobileMoney,
        nbNonEncaissees,
        montantNonEncaisse,
        totalTheorique,
        totalReel,
        ecart,
      ];
}

/// Synthèse du jour d'une serveuse, toutes catégories confondues.
class SyntheseServeuse extends Equatable {
  const SyntheseServeuse({
    required this.serveuse,
    required this.nbCommandes,
    required this.totalVentes,
    required this.encaisse,
    required this.especes,
    required this.aEncaisser,
    required this.nbAEncaisser,
    required this.nbEnPreparation,
    required this.nbPretes,
  });

  final String serveuse;
  final int nbCommandes;
  final int totalVentes;
  final int encaisse;
  final int especes;
  final int aEncaisser;
  final int nbAEncaisser;
  final int nbEnPreparation;
  final int nbPretes;

  @override
  List<Object?> get props => [
        serveuse,
        nbCommandes,
        totalVentes,
        encaisse,
        especes,
        aEncaisser,
        nbAEncaisser,
        nbEnPreparation,
        nbPretes
      ];
}

/// Réactivité du service : délai entre « prête » (cuisine) et « récupérée »
/// (serveuse), sur la journée.
class ReactiviteService extends Equatable {
  const ReactiviteService({
    required this.nbRecuperees,
    required this.delaiMoyen,
    required this.delaiMedian,
    required this.delaiMax,
    required this.parServeuse,
    required this.enAttente,
  });

  final int nbRecuperees;
  final Duration delaiMoyen;
  final Duration delaiMedian;
  final Duration delaiMax;

  /// (serveuse, nombre de récupérations, délai moyen)
  final List<(String, int, Duration)> parServeuse;

  /// Commandes prêtes pas encore récupérées : (numéro, serveuse, attente)
  final List<(int?, String?, Duration)> enAttente;

  @override
  List<Object?> get props => [nbRecuperees, delaiMoyen, delaiMedian, delaiMax, parServeuse, enAttente];
}

/// Résultat d'une clôture.
class ResultatCloture extends Equatable {
  const ResultatCloture({required this.theorique, required this.reel, required this.ecart});

  final int theorique;
  final int reel;
  final int ecart;

  @override
  List<Object?> get props => [theorique, reel, ecart];
}

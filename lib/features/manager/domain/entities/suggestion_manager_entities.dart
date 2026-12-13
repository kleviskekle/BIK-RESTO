import 'package:equatable/equatable.dart';

class SuggestionRegle extends Equatable {
  const SuggestionRegle({
    required this.id,
    this.produitDeclencheurId,
    this.produitDeclencheurNom,
    this.activiteDeclencheurId,
    this.activiteDeclencheurNom,
    required this.produitSuggereId,
    required this.produitSuggereNom,
    required this.produitSuggerePrix,
    required this.libelle,
    required this.commissionPercent,
    required this.commissionMontantCfa,
    required this.priorite,
    required this.actif,
    required this.creeLe,
  });

  final String id;
  final String? produitDeclencheurId;
  final String? produitDeclencheurNom;
  final String? activiteDeclencheurId;
  final String? activiteDeclencheurNom;
  final String produitSuggereId;
  final String produitSuggereNom;
  final int produitSuggerePrix;
  final String libelle;
  final double commissionPercent;
  final int commissionMontantCfa;
  final int priorite;
  final bool actif;
  final DateTime creeLe;

  String get declencheurLabel {
    if (produitDeclencheurNom != null && activiteDeclencheurNom != null) {
      return '$produitDeclencheurNom · $activiteDeclencheurNom';
    }
    return produitDeclencheurNom ?? activiteDeclencheurNom ?? '–';
  }

  bool get aCommission => commissionPercent > 0 || commissionMontantCfa > 0;

  @override
  List<Object?> get props => [
        id, produitDeclencheurId, activiteDeclencheurId,
        produitSuggereId, libelle, commissionPercent,
        commissionMontantCfa, priorite, actif,
      ];
}

class PerformanceSuggestion extends Equatable {
  const PerformanceSuggestion({
    required this.employeId,
    required this.employeNom,
    required this.nbVentes,
    required this.ventesCfa,
    required this.commissionsCfa,
  });

  final String employeId;
  final String employeNom;
  final int nbVentes;
  final int ventesCfa;
  final int commissionsCfa;

  @override
  List<Object?> get props =>
      [employeId, employeNom, nbVentes, ventesCfa, commissionsCfa];
}

class StatsSuggestions extends Equatable {
  const StatsSuggestions({
    required this.nbSuggestions,
    required this.totalVentesCfa,
    required this.totalCommissionsCfa,
    required this.commissionsCrediteesCfa,
    required this.topPerformers,
    this.nbAffiches = 0,
    this.tauxConversionPercent = 0,
  });

  final int nbSuggestions;
  final int totalVentesCfa;
  final int totalCommissionsCfa;
  final int commissionsCrediteesCfa;
  final List<PerformanceSuggestion> topPerformers;

  /// Nombre de fois où le popup plein écran a été affiché (30 j).
  final int nbAffiches;

  /// Taux de conversion : suggestions acceptées / affichées × 100.
  final int tauxConversionPercent;

  @override
  List<Object?> get props => [
        nbSuggestions,
        totalVentesCfa,
        totalCommissionsCfa,
        commissionsCrediteesCfa,
        topPerformers,
        nbAffiches,
        tauxConversionPercent,
      ];
}

/// Produit à fort taux — retourné par [top_produits_suggestions].
class TopProduitSuggestion extends Equatable {
  const TopProduitSuggestion({
    required this.produitId,
    required this.nom,
    required this.activiteNom,
    required this.prix,
    this.imageUrl,
    required this.nbAffiches,
    required this.nbAcceptes,
    required this.tauxConversionPercent,
    required this.commissionTotalCfa,
    required this.commissionMoyCfa,
    required this.accroche,
  });

  final String produitId;
  final String nom;
  final String activiteNom;
  final int prix;
  final String? imageUrl;
  final int nbAffiches;
  final int nbAcceptes;
  final int tauxConversionPercent;
  final int commissionTotalCfa;
  final int commissionMoyCfa;
  final String accroche;

  bool get aCommission => commissionMoyCfa > 0;

  @override
  List<Object?> get props => [produitId, nom, activiteNom, prix,
        nbAffiches, nbAcceptes, tauxConversionPercent,
        commissionTotalCfa, commissionMoyCfa];
}

class FicheSuggestionRegle {
  const FicheSuggestionRegle({
    this.id,
    this.produitDeclencheurId,
    this.activiteDeclencheurId,
    required this.produitSuggereId,
    required this.libelle,
    required this.commissionPercent,
    required this.commissionMontantCfa,
    required this.priorite,
    required this.actif,
  });

  final String? id;
  final String? produitDeclencheurId;
  final String? activiteDeclencheurId;
  final String produitSuggereId;
  final String libelle;
  final double commissionPercent;
  final int commissionMontantCfa;
  final int priorite;
  final bool actif;
}

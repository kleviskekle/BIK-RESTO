import 'package:equatable/equatable.dart';

class AchatCategorieSomme extends Equatable {
  const AchatCategorieSomme({
    required this.nom,
    required this.emoji,
    required this.montant,
  });

  final String nom;
  final String emoji;
  final int montant;

  @override
  List<Object?> get props => [nom, emoji, montant];
}

class ChargeDetailRapport extends Equatable {
  const ChargeDetailRapport({required this.libelle, required this.montant});

  final String libelle;
  final int montant;

  @override
  List<Object?> get props => [libelle, montant];
}

class RapportMensuel extends Equatable {
  const RapportMensuel({
    required this.annee,
    required this.mois,
    required this.restaurantNom,
    required this.ca,
    required this.nbCommandes,
    required this.achatsTotal,
    required this.achatParCategorie,
    required this.chargesFixes,
    required this.chargesDetail,
    required this.beneficeNet,
    required this.solde,
  });

  final int annee;
  final int mois;
  final String restaurantNom;
  final int ca;
  final int nbCommandes;
  final int achatsTotal;
  final List<AchatCategorieSomme> achatParCategorie;
  final int chargesFixes;
  final List<ChargeDetailRapport> chargesDetail;
  final int beneficeNet;
  final int solde;

  RapportPeriode toRapportPeriode() => RapportPeriode(
        debut: DateTime(annee, mois),
        fin: DateTime(annee, mois + 1, 0),
        restaurantNom: restaurantNom,
        ca: ca,
        nbCommandes: nbCommandes,
        achatsTotal: achatsTotal,
        achatParCategorie: achatParCategorie,
        chargesFixes: chargesFixes,
        chargesDetail: chargesDetail,
        beneficeNet: beneficeNet,
        solde: solde,
      );

  @override
  List<Object?> get props => [annee, mois, restaurantNom, ca, nbCommandes,
      achatsTotal, chargesFixes, beneficeNet, solde];
}

/// Rapport pour toute plage de dates (hebdomadaire ou mensuel).
class RapportPeriode extends Equatable {
  const RapportPeriode({
    required this.debut,
    required this.fin,
    required this.restaurantNom,
    required this.ca,
    required this.nbCommandes,
    required this.achatsTotal,
    required this.achatParCategorie,
    required this.chargesFixes,
    required this.chargesDetail,
    required this.beneficeNet,
    required this.solde,
  });

  final DateTime debut;
  final DateTime fin;
  final String restaurantNom;
  final int ca;
  final int nbCommandes;
  final int achatsTotal;
  final List<AchatCategorieSomme> achatParCategorie;
  final int chargesFixes;
  final List<ChargeDetailRapport> chargesDetail;
  final int beneficeNet;
  final int solde;

  @override
  List<Object?> get props => [debut, fin, restaurantNom, ca, nbCommandes,
      achatsTotal, chargesFixes, beneficeNet, solde];
}

/// Un point de tendance sur les 30 derniers jours.
class PointTendance extends Equatable {
  const PointTendance({
    required this.jour,
    required this.ca,
    required this.achats,
    required this.benefice,
  });

  final DateTime jour;
  final int ca;
  final int achats;
  final int benefice;

  @override
  List<Object?> get props => [jour, ca, achats, benefice];
}

import 'package:equatable/equatable.dart';

class CouvertureCharge extends Equatable {
  const CouvertureCharge({
    required this.id,
    required this.libelle,
    required this.montantMensuel,
    required this.ordrePriorite,
    required this.montantCouvert,
    required this.montantRestant,
    required this.couverturePct,
    this.joursRestants,
  });

  final String id;
  final String libelle;
  final int montantMensuel;
  final int ordrePriorite;
  final int montantCouvert;
  final int montantRestant;
  final int couverturePct;

  /// null si la moyenne journalière est 0 (aucune vente ce mois).
  final int? joursRestants;

  bool get couvert => couverturePct >= 100;

  @override
  List<Object?> get props => [
        id, libelle, montantMensuel, ordrePriorite,
        montantCouvert, montantRestant, couverturePct, joursRestants,
      ];
}

class StatsChargesFixes extends Equatable {
  const StatsChargesFixes({
    required this.totalCharges,
    required this.caMois,
    required this.joursEcoules,
    required this.moyenneJour,
    required this.parCharge,
  });

  final int totalCharges;
  final int caMois;
  final int joursEcoules;
  final int moyenneJour;
  final List<CouvertureCharge> parCharge;

  int get couvertureGlobalePct =>
      totalCharges == 0 ? 100 : (caMois.clamp(0, totalCharges) * 100 ~/ totalCharges);

  @override
  List<Object?> get props =>
      [totalCharges, caMois, joursEcoules, moyenneJour, parCharge];
}

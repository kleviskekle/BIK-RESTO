import 'package:equatable/equatable.dart';

/// Encaissements d'un agent (personne qui a perçu les fonds) sur la période.
class AgentCaisse extends Equatable {
  const AgentCaisse({
    required this.agentId,
    required this.nom,
    required this.role,
    required this.nb,
    required this.especes,
    required this.mobileMoney,
    required this.carte,
    required this.total,
    this.reel,
    this.ecart,
  });

  final String? agentId;
  final String nom;
  final String? role;
  final int nb;

  /// Montants théoriques (système) par mode.
  final int especes;
  final int mobileMoney;
  final int carte;
  final int total;

  /// Arrêté clôturé : espèces remises (comptées) et écart (réel − théorique espèces).
  final int? reel;
  final int? ecart;

  @override
  List<Object?> get props => [agentId, nom, role, nb, especes, mobileMoney, carte, total, reel, ecart];
}

/// Commandes non encaissées d'un vendeur (reportées au service suivant).
class NonEncaisse extends Equatable {
  const NonEncaisse({required this.nom, required this.nb, required this.montant});

  final String nom;
  final int nb;
  final int montant;

  @override
  List<Object?> get props => [nom, nb, montant];
}

/// Arrêté de caisse clôturé (rapport financier).
class ArreteCaisse extends Equatable {
  const ArreteCaisse({
    required this.id,
    required this.debut,
    required this.fin,
    required this.cloturePar,
    required this.nbEncaissements,
    required this.totalEncaisse,
    required this.totalEspeces,
    required this.totalMobileMoney,
    required this.totalCarte,
    required this.totalReelEspeces,
    required this.ecartTotal,
    required this.nbNonEncaissees,
    required this.montantNonEncaisse,
    required this.agents,
  });

  final String id;
  final DateTime debut;
  final DateTime fin;
  final String? cloturePar;
  final int nbEncaissements;
  final int totalEncaisse;
  final int totalEspeces;
  final int totalMobileMoney;
  final int totalCarte;
  final int totalReelEspeces;
  final int ecartTotal;
  final int nbNonEncaissees;
  final int montantNonEncaisse;
  final List<AgentCaisse> agents;

  @override
  List<Object?> get props => [id, debut, fin, ecartTotal, totalEncaisse, agents];
}

/// Période en cours (depuis le dernier arrêté) à clôturer.
class ArreteEnCours extends Equatable {
  const ArreteEnCours({
    required this.debut,
    required this.fin,
    required this.agents,
    required this.nonEncaissees,
    required this.dernier,
  });

  final DateTime debut;
  final DateTime fin;
  final List<AgentCaisse> agents;
  final List<NonEncaisse> nonEncaissees;
  final ArreteCaisse? dernier;

  int get totalEncaisse => agents.fold(0, (s, a) => s + a.total);
  int get totalEspeces => agents.fold(0, (s, a) => s + a.especes);
  int get totalMobileMoney => agents.fold(0, (s, a) => s + a.mobileMoney);
  int get totalCarte => agents.fold(0, (s, a) => s + a.carte);
  int get nbNonEncaissees => nonEncaissees.fold(0, (s, n) => s + n.nb);
  int get montantNonEncaisse => nonEncaissees.fold(0, (s, n) => s + n.montant);

  @override
  List<Object?> get props => [debut, fin, agents, nonEncaissees, dernier];
}

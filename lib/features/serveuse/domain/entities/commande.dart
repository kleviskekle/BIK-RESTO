import 'package:equatable/equatable.dart';

import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/remise_caisse_statut.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

/// Accusé de création renvoyé par le serveur.
class CommandeCreee extends Equatable {
  const CommandeCreee({required this.id, required this.numero, required this.total});

  final String id;
  final int? numero;
  final int total;

  @override
  List<Object?> get props => [id, numero, total];
}

/// Ligne de la liste « Mes commandes ».
class CommandeResume extends Equatable {
  const CommandeResume({
    required this.id,
    required this.numero,
    required this.type,
    required this.numTable,
    required this.statut,
    required this.total,
    required this.nbArticles,
    required this.creeLe,
    this.encaissee = false,
    this.modePaiement,
    this.preteLe,
    this.recupereeLe,
    this.lignes = const [],
    this.remiseCaisseStatut,
  });

  final String id;
  final int? numero;
  final TypeCommande type;
  final String? numTable;
  final StatutCommande statut;
  final int total;
  final int nbArticles;
  final DateTime creeLe;
  final bool encaissee;
  final ModePaiement? modePaiement;

  /// Passage à « prête » (cuisine) et récupération (serveuse).
  final DateTime? preteLe;
  final DateTime? recupereeLe;

  /// Articles (quantité, produit) : affichés sur l'écran de récupération.
  final List<(int, String)> lignes;

  /// Remise de fonds à la caisse : null = pas encore envoyée.
  final RemiseCaisseStatut? remiseCaisseStatut;

  bool get annulee => statut == StatutCommande.annulee;

  /// Sur place, servie (prête / récupérée / servie) mais pas encore payée :
  /// argent à récupérer à table (« Récupérer l'argent 💰 »).
  bool get argentARecuperer =>
      type == TypeCommande.surPlace &&
      !encaissee &&
      !annulee &&
      (statut == StatutCommande.prete || statut == StatutCommande.recuperee || statut == StatutCommande.servie);

  /// Prête en cuisine, pas encore récupérée : bloque la prise de commande.
  bool get aRecuperer => statut == StatutCommande.prete;

  @override
  List<Object?> get props => [
        id,
        numero,
        type,
        numTable,
        statut,
        total,
        nbArticles,
        creeLe,
        encaissee,
        modePaiement,
        preteLe,
        recupereeLe,
        lignes,
        remiseCaisseStatut,
      ];
}

/// Commandes à récupérer, la plus ancienne d'abord.
List<CommandeResume> commandesARecuperer(List<CommandeResume> commandes) =>
    commandes.where((c) => c.aRecuperer).toList()
      ..sort((a, b) => (a.preteLe ?? a.creeLe).compareTo(b.preteLe ?? b.creeLe));

/// Compteur « Mes ventes du jour » de l'employé, calculé sur ses commandes.
class MesVentes extends Equatable {
  const MesVentes({
    required this.total,
    required this.encaisse,
    required this.especes,
    required this.nbCommandes,
    required this.nbAEncaisser,
    required this.aEncaisser,
  });

  factory MesVentes.depuis(List<CommandeResume> commandes) {
    final valides = commandes.where((c) => !c.annulee);
    final encaissees = valides.where((c) => c.encaissee);
    final aRecuperer = valides.where((c) => c.argentARecuperer);
    return MesVentes(
      total: valides.fold(0, (s, c) => s + c.total),
      encaisse: encaissees.fold(0, (s, c) => s + c.total),
      especes: encaissees.where((c) => c.modePaiement == ModePaiement.espece).fold(0, (s, c) => s + c.total),
      nbCommandes: valides.length,
      nbAEncaisser: aRecuperer.length,
      aEncaisser: aRecuperer.fold(0, (s, c) => s + c.total),
    );
  }

  /// Ventes du jour (hors annulations).
  final int total;

  /// Dont encaissé (tous modes).
  final int encaisse;

  /// À encaisser : commandes Sur place servies dont l'argent n'est pas encore
  /// récupéré. (À emporter : encaissé au retrait ; en cuisine : pas encore dû.)
  final int aEncaisser;

  /// Dont encaissé en espèces : ce que l'employée doit avoir en caisse.
  final int especes;
  final int nbCommandes;
  final int nbAEncaisser;

  @override
  List<Object?> get props => [total, encaisse, especes, nbCommandes, nbAEncaisser, aEncaisser];
}

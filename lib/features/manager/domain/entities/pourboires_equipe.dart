import 'package:equatable/equatable.dart';

int _int(Object? v) => (v as num?)?.round() ?? 0;

/// Pourboire d'une serveuse, vu par le manager.
class PourboireServeuse extends Equatable {
  const PourboireServeuse({
    required this.id,
    required this.nom,
    required this.actif,
    required this.solde,
    required this.jourFcfa,
    required this.produitsJour,
    required this.semaineFcfa,
    required this.totalPayeFcfa,
    this.dernierPaiementLe,
  });

  factory PourboireServeuse.depuisJson(Map<String, dynamic> j) => PourboireServeuse(
        id: j['id'] as String,
        nom: (j['nom'] as String?) ?? '',
        actif: (j['actif'] as bool?) ?? true,
        solde: _int(j['solde']),
        jourFcfa: _int(j['jour_cfa']),
        produitsJour: _int(j['produits_jour']),
        semaineFcfa: _int(j['semaine_cfa']),
        totalPayeFcfa: _int(j['total_paye_cfa']),
        dernierPaiementLe: DateTime.tryParse(j['dernier_paiement_le'] as String? ?? '')?.toLocal(),
      );

  final String id;
  final String nom;
  final bool actif;

  /// Reste à remettre à la serveuse.
  final int solde;
  final int jourFcfa;
  final int produitsJour;

  /// Gagné sur les 7 derniers jours (aujourd'hui compris).
  final int semaineFcfa;
  final int totalPayeFcfa;
  final DateTime? dernierPaiementLe;

  @override
  List<Object?> get props =>
      [id, nom, actif, solde, jourFcfa, produitsJour, semaineFcfa, totalPayeFcfa, dernierPaiementLe];
}

/// Pourboire déjà remis à une serveuse (ligne 'paiement', migration 088).
class RemisePourboire extends Equatable {
  const RemisePourboire({
    required this.id,
    required this.utilisateurId,
    required this.serveuse,
    required this.montantFcfa,
    required this.remisPar,
    required this.le,
  });

  factory RemisePourboire.depuisJson(Map<String, dynamic> j) => RemisePourboire(
        id: (j['id'] as String?) ?? '',
        utilisateurId: (j['utilisateur_id'] as String?) ?? '',
        serveuse: (j['serveuse'] as String?) ?? '',
        montantFcfa: _int(j['montant_cfa']),
        remisPar: (j['remis_par'] as String?) ?? '',
        le: DateTime.tryParse(j['cree_le'] as String? ?? '')?.toLocal(),
      );

  final String id;
  final String utilisateurId;
  final String serveuse;

  /// Montant remis (positif).
  final int montantFcfa;

  /// Prénom de la personne qui a remis l'argent (manager ou admin).
  final String remisPar;
  final DateTime? le;

  @override
  List<Object?> get props => [id, utilisateurId, serveuse, montantFcfa, remisPar, le];
}

class PourboiresEquipe extends Equatable {
  const PourboiresEquipe({
    required this.montantParProduit,
    required this.serveuses,
    this.palierProduits = 0,
    this.montantAuDela = 0,
    this.seuilPrix = 0,
    this.montantProduitCher = 0,
    this.palierVentes = 0,
  });

  factory PourboiresEquipe.depuisJson(Map<String, dynamic> j) => PourboiresEquipe(
        montantParProduit: _int(j['montant_par_produit_cfa']),
        palierProduits: _int(j['palier_produits']),
        montantAuDela: _int(j['montant_au_dela_cfa']),
        seuilPrix: _int(j['seuil_prix_cfa']),
        montantProduitCher: _int(j['montant_produit_cher_cfa']),
        palierVentes: _int(j['palier_ventes_cfa']),
        serveuses: ((j['serveuses'] as List?) ?? const [])
            .map((e) => PourboireServeuse.depuisJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  /// Montant crédité par produit vendu (0 = désactivé).
  final int montantParProduit;
  final List<PourboireServeuse> serveuses;

  /// Produits du jour à partir desquels chaque produit rapporte
  /// [montantAuDela] (0 = pas de palier).
  final int palierProduits;
  final int montantAuDela;

  /// Produits à partir de [seuilPrix] : [montantProduitCher] par produit
  /// (0 = désactivé).
  final int seuilPrix;
  final int montantProduitCher;

  /// Félicitations à la serveuse tous les [palierVentes] FCFA de ventes
  /// encaissées du jour (0 = aucun message).
  final int palierVentes;

  bool get aPalier => palierProduits > 0 && montantAuDela > 0;
  bool get aPalierPrix => seuilPrix > 0 && montantProduitCher > 0;

  int get totalSolde => serveuses.fold(0, (s, e) => s + e.solde);
  int get totalJour => serveuses.fold(0, (s, e) => s + e.jourFcfa);
  int get totalPaye => serveuses.fold(0, (s, e) => s + e.totalPayeFcfa);

  @override
  List<Object?> get props => [montantParProduit, serveuses, palierProduits, montantAuDela, seuilPrix, montantProduitCher, palierVentes];
}

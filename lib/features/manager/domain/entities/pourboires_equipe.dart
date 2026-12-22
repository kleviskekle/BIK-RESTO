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
    this.jourRestaurantFcfa = 0,
    this.jourBiereFcfa = 0,
    this.semaineRestaurantFcfa = 0,
    this.semaineBiereFcfa = 0,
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
        jourRestaurantFcfa: _int(j['jour_restaurant_cfa']),
        jourBiereFcfa: _int(j['jour_biere_cfa']),
        semaineRestaurantFcfa: _int(j['semaine_restaurant_cfa']),
        semaineBiereFcfa: _int(j['semaine_biere_cfa']),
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

  /// Détail du jour et des 7 jours par part (migration 091).
  final int jourRestaurantFcfa;
  final int jourBiereFcfa;
  final int semaineRestaurantFcfa;
  final int semaineBiereFcfa;

  @override
  List<Object?> get props => [
        id, nom, actif, solde, jourFcfa, produitsJour, semaineFcfa, totalPayeFcfa, dernierPaiementLe,
        jourRestaurantFcfa, jourBiereFcfa, semaineRestaurantFcfa, semaineBiereFcfa,
      ];
}

/// Réglages d'une part du pourboire (restaurant ou bière, migration 091).
class ReglagesPartPourboire extends Equatable {
  const ReglagesPartPourboire({
    required this.montantParProduit,
    this.palierProduits = 0,
    this.montantAuDela = 0,
    this.seuilPrix = 0,
    this.montantProduitCher = 0,
  });

  factory ReglagesPartPourboire.depuisJson(Map<String, dynamic> j) => ReglagesPartPourboire(
        montantParProduit: _int(j['montant_par_produit_cfa']),
        palierProduits: _int(j['palier_produits']),
        montantAuDela: _int(j['montant_au_dela_cfa']),
        seuilPrix: _int(j['seuil_prix_cfa']),
        montantProduitCher: _int(j['montant_produit_cher_cfa']),
      );

  final int montantParProduit;
  final int palierProduits;
  final int montantAuDela;
  final int seuilPrix;
  final int montantProduitCher;

  bool get actif => montantParProduit > 0;
  bool get aPalier => palierProduits > 0 && montantAuDela > 0;
  bool get aPalierPrix => seuilPrix > 0 && montantProduitCher > 0;

  @override
  List<Object?> get props => [montantParProduit, palierProduits, montantAuDela, seuilPrix, montantProduitCher];
}

/// Catégorie du menu et la part du pourboire où ses produits comptent.
class ActivitePourboire extends Equatable {
  const ActivitePourboire({required this.id, required this.nom, required this.biere, this.icone});

  factory ActivitePourboire.depuisJson(Map<String, dynamic> j) => ActivitePourboire(
        id: (j['id'] as String?) ?? '',
        nom: (j['nom'] as String?) ?? '',
        icone: j['icone'] as String?,
        biere: j['part'] == 'biere',
      );

  final String id;
  final String nom;
  final String? icone;

  /// Vrai = produits comptés dans la part bière ; faux = part restaurant.
  final bool biere;

  @override
  List<Object?> get props => [id, nom, icone, biere];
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
    this.biere,
    this.activites = const [],
  });

  factory PourboiresEquipe.depuisJson(Map<String, dynamic> j) => PourboiresEquipe(
        montantParProduit: _int(j['montant_par_produit_cfa']),
        palierProduits: _int(j['palier_produits']),
        montantAuDela: _int(j['montant_au_dela_cfa']),
        seuilPrix: _int(j['seuil_prix_cfa']),
        montantProduitCher: _int(j['montant_produit_cher_cfa']),
        palierVentes: _int(j['palier_ventes_cfa']),
        biere: j['biere'] is Map
            ? ReglagesPartPourboire.depuisJson(Map<String, dynamic>.from(j['biere'] as Map))
            : null,
        activites: ((j['activites'] as List?) ?? const [])
            .map((e) => ActivitePourboire.depuisJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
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

  /// Réglages de la part bière ; null tant que la base n'a pas la
  /// migration 091 (pourboire en une seule part).
  final ReglagesPartPourboire? biere;

  /// Catégories du menu de l'établissement et leur part.
  final List<ActivitePourboire> activites;

  bool get separe => biere != null;

  /// Réglages de la part restaurant (ou part unique avant 091).
  ReglagesPartPourboire get restaurant => ReglagesPartPourboire(
        montantParProduit: montantParProduit,
        palierProduits: palierProduits,
        montantAuDela: montantAuDela,
        seuilPrix: seuilPrix,
        montantProduitCher: montantProduitCher,
      );

  bool get aPalier => palierProduits > 0 && montantAuDela > 0;
  bool get aPalierPrix => seuilPrix > 0 && montantProduitCher > 0;

  int get totalSolde => serveuses.fold(0, (s, e) => s + e.solde);
  int get totalJour => serveuses.fold(0, (s, e) => s + e.jourFcfa);
  int get totalPaye => serveuses.fold(0, (s, e) => s + e.totalPayeFcfa);
  int get totalJourRestaurant => serveuses.fold(0, (s, e) => s + e.jourRestaurantFcfa);
  int get totalJourBiere => serveuses.fold(0, (s, e) => s + e.jourBiereFcfa);

  @override
  List<Object?> get props => [
        montantParProduit, serveuses, palierProduits, montantAuDela, seuilPrix, montantProduitCher,
        palierVentes, biere, activites,
      ];
}

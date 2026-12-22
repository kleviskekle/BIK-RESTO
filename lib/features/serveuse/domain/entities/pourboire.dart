import 'package:equatable/equatable.dart';

enum PourboireTransactionType { pourboire, annulation, paiement, ajustement }

PourboireTransactionType _type(String? v) => switch (v) {
      'annulation' => PourboireTransactionType.annulation,
      'paiement' => PourboireTransactionType.paiement,
      'ajustement' => PourboireTransactionType.ajustement,
      _ => PourboireTransactionType.pourboire,
    };

int _int(Object? v) => (v as num?)?.round() ?? 0;

/// Une ligne du relevé « Pourboire » (séparé des commissions du Menu Top).
class PourboireTransaction extends Equatable {
  const PourboireTransaction({
    required this.id,
    required this.type,
    required this.montantFcfa,
    required this.nbProduits,
    required this.description,
    required this.creeLe,
    this.commandeId,
    this.montantRestaurantFcfa = 0,
    this.montantBiereFcfa = 0,
  });

  factory PourboireTransaction.depuisJson(Map<String, dynamic> j) => PourboireTransaction(
        id: j['id'] as String,
        type: _type(j['type'] as String?),
        montantFcfa: _int(j['montant_cfa']),
        nbProduits: _int(j['nb_produits']),
        description: (j['description'] as String?) ?? '',
        creeLe: DateTime.tryParse(j['cree_le'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        commandeId: j['commande_id'] as String?,
        montantRestaurantFcfa: _int(j['montant_restaurant_cfa']),
        montantBiereFcfa: _int(j['montant_biere_cfa']),
      );

  final String id;
  final PourboireTransactionType type;

  /// Positif = crédit, négatif = débit (annulation, pourboire remis).
  final int montantFcfa;
  final int nbProduits;
  final String description;
  final DateTime creeLe;
  final String? commandeId;

  /// Détail par part (migration 091) : restaurant et bière. 0 et 0 pour les
  /// remises et les lignes d'avant la séparation.
  final int montantRestaurantFcfa;
  final int montantBiereFcfa;

  bool get estCredit => montantFcfa > 0;

  /// Vrai quand la ligne contient les deux parts (à détailler à l'écran).
  bool get aDeuxParts => montantRestaurantFcfa != 0 && montantBiereFcfa != 0;

  @override
  List<Object?> get props => [
        id, type, montantFcfa, nbProduits, description, creeLe, commandeId,
        montantRestaurantFcfa, montantBiereFcfa,
      ];
}

/// Une des deux parts du pourboire (restaurant ou bière, migration 091) :
/// ses réglages et ce qu'elle a rapporté aujourd'hui.
class PartPourboire extends Equatable {
  const PartPourboire({
    required this.montantParProduit,
    this.palierProduits = 0,
    this.montantAuDela = 0,
    this.seuilPrix = 0,
    this.montantProduitCher = 0,
    this.jourFcfa = 0,
    this.produitsJour = 0,
  });

  factory PartPourboire.depuisJson(Map<String, dynamic> j) => PartPourboire(
        montantParProduit: _int(j['montant_par_produit_cfa']),
        palierProduits: _int(j['palier_produits']),
        montantAuDela: _int(j['montant_au_dela_cfa']),
        seuilPrix: _int(j['seuil_prix_cfa']),
        montantProduitCher: _int(j['montant_produit_cher_cfa']),
        jourFcfa: _int(j['jour_cfa']),
        produitsJour: _int(j['produits_jour']),
      );

  /// Montant par produit vendu (0 = part désactivée).
  final int montantParProduit;
  final int palierProduits;
  final int montantAuDela;
  final int seuilPrix;
  final int montantProduitCher;

  /// Gagné aujourd'hui sur cette part et nombre de produits comptés.
  final int jourFcfa;
  final int produitsJour;

  bool get actif => montantParProduit > 0;
  bool get aPalier => palierProduits > 0 && montantAuDela > 0;
  bool get aPalierPrix => seuilPrix > 0 && montantProduitCher > 0;
  bool get palierAtteint => aPalier && produitsJour >= palierProduits;
  int get restantAvantPalier =>
      aPalier ? (palierProduits - produitsJour).clamp(0, palierProduits) : 0;

  /// Progression 0 → 1 vers le palier du jour de cette part.
  double get progressionPalier =>
      aPalier ? (produitsJour / palierProduits).clamp(0.0, 1.0) : 0;

  /// Ce que rapporterait maintenant un produit de cette part vendu à [prix] :
  /// le plus élevé du montant du palier du jour et de celui du produit cher.
  int gainPour(num prix) {
    if (!actif || prix <= 0) return 0;
    final jour = palierAtteint ? montantAuDela : montantParProduit;
    final cher = aPalierPrix && prix >= seuilPrix ? montantProduitCher : 0;
    return jour > cher ? jour : cher;
  }

  @override
  List<Object?> get props => [
        montantParProduit, palierProduits, montantAuDela, seuilPrix,
        montantProduitCher, jourFcfa, produitsJour,
      ];
}

/// Solde « Pourboire » de l'employé connecté : un montant fixe par produit
/// vendu, crédité par le serveur à l'encaissement de la commande. Un seul
/// solde, calculé en deux parts (restaurant et bière) depuis la migration 091.
class PourboireSolde extends Equatable {
  const PourboireSolde({
    required this.solde,
    required this.jourFcfa,
    required this.produitsJour,
    required this.montantParProduit,
    required this.transactions,
    this.palierProduits = 0,
    this.montantAuDela = 0,
    this.seuilPrix = 0,
    this.montantProduitCher = 0,
    this.eligible = true,
    this.ventesJour = 0,
    this.palierVentes = 0,
    this.partRestaurant,
    this.biere,
    this.activitesBiere = const {},
  });

  factory PourboireSolde.depuisJson(Map<String, dynamic> j) => PourboireSolde(
        solde: _int(j['solde']),
        jourFcfa: _int(j['jour_cfa']),
        produitsJour: _int(j['produits_jour']),
        montantParProduit: _int(j['montant_par_produit_cfa']),
        palierProduits: _int(j['palier_produits']),
        montantAuDela: _int(j['montant_au_dela_cfa']),
        seuilPrix: _int(j['seuil_prix_cfa']),
        montantProduitCher: _int(j['montant_produit_cher_cfa']),
        eligible: (j['eligible'] as bool?) ?? true,
        ventesJour: _int(j['ventes_jour_cfa']),
        palierVentes: _int(j['palier_ventes_cfa']),
        partRestaurant: j['restaurant'] is Map
            ? PartPourboire.depuisJson(Map<String, dynamic>.from(j['restaurant'] as Map))
            : null,
        biere: j['biere'] is Map
            ? PartPourboire.depuisJson(Map<String, dynamic>.from(j['biere'] as Map))
            : null,
        activitesBiere: ((j['activites_biere'] as List?) ?? const []).map((e) => '$e').toSet(),
        transactions: ((j['transactions'] as List?) ?? const [])
            .map((e) => PourboireTransaction.depuisJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  /// Solde à recevoir (pourboires gagnés moins ceux déjà remis).
  final int solde;

  /// Gagné aujourd'hui (net des annulations).
  final int jourFcfa;
  final int produitsJour;

  /// Montant par produit vendu réglé par le manager (0 = désactivé).
  final int montantParProduit;
  final List<PourboireTransaction> transactions;

  /// Nombre de produits du jour à partir duquel chaque produit rapporte
  /// [montantAuDela] au lieu de [montantParProduit] (0 = pas de palier).
  final int palierProduits;
  final int montantAuDela;

  /// Produits vendus au moins [seuilPrix] : rapportent [montantProduitCher]
  /// si c'est plus que le palier du jour (0 = désactivé).
  final int seuilPrix;
  final int montantProduitCher;

  /// Seuls les comptes serveuse reçoivent un pourboire.
  final bool eligible;

  /// Ventes encaissées aujourd'hui (FCFA) et pas des félicitations
  /// (25 000 = message à 25 000, 50 000, 75 000… ; 0 = pas de message).
  final int ventesJour;
  final int palierVentes;

  /// Nombre de paliers de ventes passés aujourd'hui (2 pour 50 000 sur 25 000).
  int get niveauVentes => palierVentes > 0 ? ventesJour ~/ palierVentes : 0;

  /// Part restaurant envoyée par le serveur (migration 091) ; null avant.
  final PartPourboire? partRestaurant;

  /// Part bière (migration 091) ; null tant que la base n'est pas à jour :
  /// tout est alors compté comme une seule part.
  final PartPourboire? biere;

  /// Catégories du menu (activite_id) dont les produits sont comptés en bière.
  final Set<String> activitesBiere;

  /// Pourboire en deux parts (restaurant + bière) ?
  bool get separe => biere != null;

  /// Part restaurant (ou part unique avant la séparation).
  PartPourboire get restaurant =>
      partRestaurant ??
      PartPourboire(
        montantParProduit: montantParProduit,
        palierProduits: palierProduits,
        montantAuDela: montantAuDela,
        seuilPrix: seuilPrix,
        montantProduitCher: montantProduitCher,
        jourFcfa: jourFcfa,
        produitsJour: produitsJour,
      );

  /// Au moins une part rapporte quelque chose.
  bool get actif => restaurant.actif || (biere?.actif ?? false);

  /// Part d'un produit selon sa catégorie du menu.
  PartPourboire partDe(String? activiteId) =>
      biere != null && activiteId != null && activitesBiere.contains(activiteId)
          ? biere!
          : restaurant;

  bool get aPalier => restaurant.aPalier;
  bool get aPalierPrix => restaurant.aPalierPrix;

  /// Ce que rapporterait maintenant un produit vendu à [prix] (0 si le compte
  /// n'y a pas droit ou si la part est désactivée). [activiteId] : catégorie
  /// du produit, pour savoir s'il compte en restaurant ou en bière.
  int gainPour(num prix, {String? activiteId}) {
    if (!eligible) return 0;
    return partDe(activiteId).gainPour(prix);
  }

  /// Palier du jour de la part restaurant.
  bool get palierAtteint => restaurant.palierAtteint;
  int get restantAvantPalier => restaurant.restantAvantPalier;
  double get progressionPalier => restaurant.progressionPalier;

  @override
  List<Object?> get props => [
        solde, jourFcfa, produitsJour, montantParProduit, transactions,
        palierProduits, montantAuDela, seuilPrix, montantProduitCher, eligible,
        ventesJour, palierVentes, partRestaurant, biere, activitesBiere,
      ];
}

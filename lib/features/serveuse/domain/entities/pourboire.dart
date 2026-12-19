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
  });

  factory PourboireTransaction.depuisJson(Map<String, dynamic> j) => PourboireTransaction(
        id: j['id'] as String,
        type: _type(j['type'] as String?),
        montantFcfa: _int(j['montant_cfa']),
        nbProduits: _int(j['nb_produits']),
        description: (j['description'] as String?) ?? '',
        creeLe: DateTime.tryParse(j['cree_le'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        commandeId: j['commande_id'] as String?,
      );

  final String id;
  final PourboireTransactionType type;

  /// Positif = crédit, négatif = débit (annulation, pourboire remis).
  final int montantFcfa;
  final int nbProduits;
  final String description;
  final DateTime creeLe;
  final String? commandeId;

  bool get estCredit => montantFcfa > 0;

  @override
  List<Object?> get props => [id, type, montantFcfa, nbProduits, description, creeLe, commandeId];
}

/// Solde « Pourboire » de l'employé connecté : un montant fixe par produit
/// vendu, crédité par le serveur à l'encaissement de la commande.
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

  bool get aPalier => palierProduits > 0 && montantAuDela > 0;
  bool get aPalierPrix => seuilPrix > 0 && montantProduitCher > 0;

  /// Ce que rapporterait maintenant un produit vendu à [prix] (0 si le compte
  /// n'y a pas droit ou si le pourboire est désactivé). Le plus élevé du
  /// montant du palier du jour et de celui du produit cher.
  int gainPour(num prix) {
    if (!eligible || montantParProduit <= 0 || prix <= 0) return 0;
    final jour = palierAtteint ? montantAuDela : montantParProduit;
    final cher = aPalierPrix && prix >= seuilPrix ? montantProduitCher : 0;
    return jour > cher ? jour : cher;
  }
  bool get palierAtteint => aPalier && produitsJour >= palierProduits;
  int get restantAvantPalier =>
      aPalier ? (palierProduits - produitsJour).clamp(0, palierProduits) : 0;

  /// Progression 0 → 1 vers le palier du jour.
  double get progressionPalier =>
      aPalier ? (produitsJour / palierProduits).clamp(0.0, 1.0) : 0;

  @override
  List<Object?> get props => [
        solde, jourFcfa, produitsJour, montantParProduit, transactions,
        palierProduits, montantAuDela, seuilPrix, montantProduitCher, eligible,
        ventesJour, palierVentes,
      ];
}

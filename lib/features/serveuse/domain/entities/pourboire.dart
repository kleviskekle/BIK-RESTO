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
  });

  factory PourboireSolde.depuisJson(Map<String, dynamic> j) => PourboireSolde(
        solde: _int(j['solde']),
        jourFcfa: _int(j['jour_cfa']),
        produitsJour: _int(j['produits_jour']),
        montantParProduit: _int(j['montant_par_produit_cfa']),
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

  @override
  List<Object?> get props => [solde, jourFcfa, produitsJour, montantParProduit, transactions];
}

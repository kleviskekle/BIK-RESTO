import 'package:equatable/equatable.dart';

enum WalletTransactionType { commission, retrait, ajustement, extourne }

/// Une ligne du relevé de wallet de l'employé.
class WalletTransaction extends Equatable {
  const WalletTransaction({
    required this.id,
    required this.type,
    required this.montantFcfa,
    required this.description,
    required this.creeLe,
    this.commandeId,
  });

  final String id;
  final WalletTransactionType type;

  /// Positif = crédit, négatif = débit.
  final int montantFcfa;
  final String description;
  final DateTime creeLe;
  final String? commandeId;

  bool get estCredit => montantFcfa > 0;

  @override
  List<Object?> get props =>
      [id, type, montantFcfa, description, creeLe, commandeId];
}

/// Solde, compteur du jour et historique des 20 dernières transactions.
///
/// Sécurité : une commission n'est « créditée » qu'à l'encaissement de la
/// commande (trigger serveur). Avant, elle est « en attente » ; elle est
/// annulée si l'article est retiré ou la commande annulée (extourne si besoin).
class WalletSolde extends Equatable {
  const WalletSolde({
    required this.solde,
    required this.transactions,
    this.crediteJourFcfa,
    this.nbVentesJour = 0,
    this.enAttenteFcfa = 0,
    this.nbEnAttente = 0,
    this.objectifJourFcfa = 0,
    this.commissionMoyenneFcfa = 0,
    this.ventesRestantes = 0,
  });

  /// Solde cumulé en FCFA.
  final int solde;
  final List<WalletTransaction> transactions;

  /// Cumul net crédité aujourd'hui (serveur, fuseau du restaurant).
  final int? crediteJourFcfa;
  final int nbVentesJour;

  /// Commissions potentielles : commandes pas encore encaissées.
  final int enAttenteFcfa;
  final int nbEnAttente;

  final int objectifJourFcfa;
  final int commissionMoyenneFcfa;

  /// Nombre de ventes suggérées restant pour atteindre l'objectif du jour.
  final int ventesRestantes;

  /// Somme des commissions créditées aujourd'hui.
  int get commissionsAujourdhui {
    if (crediteJourFcfa != null) return crediteJourFcfa!;
    final now = DateTime.now();
    return transactions
        .where((t) =>
            (t.type == WalletTransactionType.commission ||
                t.type == WalletTransactionType.extourne) &&
            t.creeLe.year == now.year &&
            t.creeLe.month == now.month &&
            t.creeLe.day == now.day)
        .fold(0, (sum, t) => sum + t.montantFcfa);
  }

  bool get aObjectif => objectifJourFcfa > 0;
  bool get objectifAtteint => aObjectif && commissionsAujourdhui >= objectifJourFcfa;

  /// Progression 0 → 1 vers l'objectif du jour.
  double get progressionObjectif =>
      aObjectif ? (commissionsAujourdhui / objectifJourFcfa).clamp(0.0, 1.0) : 0;

  /// Message de motivation (« Plus que 2 ventes suggérées… »).
  String get messageObjectif {
    if (!aObjectif) return '';
    if (objectifAtteint) return 'Objectif du jour atteint, bravo !';
    final n = ventesRestantes > 0 ? ventesRestantes : 1;
    return 'Plus que $n vente${n > 1 ? 's' : ''} suggérée${n > 1 ? 's' : ''} '
        'pour atteindre votre objectif du jour';
  }

  @override
  List<Object?> get props => [
        solde, transactions, crediteJourFcfa, nbVentesJour, enAttenteFcfa,
        nbEnAttente, objectifJourFcfa, commissionMoyenneFcfa, ventesRestantes,
      ];
}

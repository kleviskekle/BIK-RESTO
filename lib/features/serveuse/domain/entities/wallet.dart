import 'package:equatable/equatable.dart';

enum WalletTransactionType { commission, retrait, ajustement }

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

/// Solde actuel et historique des 20 dernières transactions.
class WalletSolde extends Equatable {
  const WalletSolde({
    required this.solde,
    required this.transactions,
  });

  /// Solde cumulé en FCFA.
  final int solde;
  final List<WalletTransaction> transactions;

  /// Somme des commissions créditées aujourd'hui (UTC local).
  int get commissionsAujourdhui {
    final now = DateTime.now();
    return transactions
        .where((t) =>
            t.type == WalletTransactionType.commission &&
            t.estCredit &&
            t.creeLe.year  == now.year &&
            t.creeLe.month == now.month &&
            t.creeLe.day   == now.day)
        .fold(0, (sum, t) => sum + t.montantFcfa);
  }

  @override
  List<Object?> get props => [solde, transactions];
}

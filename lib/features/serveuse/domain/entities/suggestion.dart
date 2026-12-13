import 'package:equatable/equatable.dart';

import '../../../../core/utils/fcfa.dart';

enum SuggestionSource { regle, frequence, intelligent, fallback, categorie }

/// Résultat retourné par [afficherPopupSuggestion].
/// Distingue « rien ajouté », « article seul », « duo (article + combo) ».
enum SuggestionResultat { rien, article, duo }

/// Article associé proposé en combiné avec la suggestion principale.
class SuggestionComboItem extends Equatable {
  const SuggestionComboItem({
    required this.produitId,
    required this.nom,
    required this.prix,
  });

  final String produitId;
  final String nom;
  final int prix;

  @override
  List<Object?> get props => [produitId, nom, prix];
}

/// Produit suggéré à ajouter au panier en cours.
class SuggestionProduit extends Equatable {
  const SuggestionProduit({
    required this.produitId,
    required this.nom,
    required this.prix,
    required this.activiteId,
    required this.activiteNom,
    this.imageUrl,
    required this.raisonLabel,
    required this.source,
    this.regleId,
    this.commissionPercent = 0,
    this.commissionMontantFcfa = 0,
    this.comboItem,
  });

  final String produitId;
  final String nom;
  final int prix;
  final String activiteId;
  final String activiteNom;
  final String? imageUrl;

  /// Phrase courte affichée dans le popup (ex. "Souvent commandé ensemble").
  final String raisonLabel;

  final SuggestionSource source;

  /// ID de la règle manager qui a déclenché cette suggestion (nullable).
  final String? regleId;

  final double commissionPercent;

  /// Montant de commission calculé côté serveur (FCFA).
  /// Vaut 0 si aucune commission n'est configurée.
  final int commissionMontantFcfa;

  /// Article associé à proposer en duo (nullable — absent si pas de combo).
  final SuggestionComboItem? comboItem;

  bool get aCommission => commissionMontantFcfa > 0 || commissionPercent > 0;
  bool get aCombo      => comboItem != null;

  int get commissionEffective => commissionMontantFcfa > 0
      ? commissionMontantFcfa
      : (prix * commissionPercent / 100).round();

  /// Phrase naturelle prête à être prononcée par la serveuse au client.
  String get phraseAccroche {
    final p = Fcfa.formater(prix);
    if (comboItem != null) {
      final pDuo = Fcfa.formater(prix + comboItem!.prix);
      return 'Pour $pDuo, emportez $nom + ${comboItem!.nom} en duo ?';
    }
    final lower = activiteNom.toLowerCase();
    final estBoisson = lower.contains('bar') || lower.contains('bois') ||
        lower.contains('soda') || lower.contains('jus') || lower.contains('drink');
    final estGrill = lower.contains('grill') || lower.contains('broch');
    if (estBoisson) return 'Et pour accompagner, $nom à $p — je le rajoute ?';
    if (estGrill) return 'Et $nom à $p pour compléter votre commande ?';
    if (aCommission) return 'Je vous propose $nom à $p — cela va bien avec votre choix.';
    if (raisonLabel.contains('ensemble') || raisonLabel.contains('commandé')) {
      return 'Nos clients prennent souvent $nom avec ça, à $p — vous essayez ?';
    }
    return 'Pour compléter, $nom à $p — cela vous tente ?';
  }

  @override
  List<Object?> get props => [
        produitId, nom, prix, activiteId, activiteNom, imageUrl,
        raisonLabel, source, regleId, commissionPercent, commissionMontantFcfa,
        comboItem,
      ];
}

/// Suggestion acceptée par la serveuse, en attente d'enregistrement.
/// Stockée dans [suggestionsAccepteesProvider] jusqu'au submit de la commande.
class SuggestionAcceptee extends Equatable {
  const SuggestionAcceptee({
    required this.produitId,
    this.regleId,
    this.commissionPercent = 0,
    this.commissionMontantFcfa = 0,
  });

  final String produitId;
  final String? regleId;
  final double commissionPercent;
  final int commissionMontantFcfa;

  @override
  List<Object?> get props =>
      [produitId, regleId, commissionPercent, commissionMontantFcfa];
}

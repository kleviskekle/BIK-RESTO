import 'package:equatable/equatable.dart';

import '../services/accroche_orale.dart';

enum SuggestionSource { regle, frequence, intelligent, fallback, categorie, combo }

/// Résultat retourné par [afficherPopupSuggestion].
/// Distingue « rien ajouté », « article seul », « combiné complet ».
enum SuggestionResultat { rien, article, duo }

/// Famille commerciale d'un article (calculée côté serveur).
enum FamilleArticle { boisson, accompagnement, plat, dessert, snack, autre }

FamilleArticle familleDepuisCode(String? code) => switch (code) {
      'boisson' => FamilleArticle.boisson,
      'accompagnement' => FamilleArticle.accompagnement,
      'plat' => FamilleArticle.plat,
      'dessert' => FamilleArticle.dessert,
      'snack' => FamilleArticle.snack,
      _ => FamilleArticle.autre,
    };

/// Contexte de service détecté par le moteur (charge + heure + jour).
enum ContexteService { pointe, soiree, midiSemaine, calme, normal }

ContexteService contexteDepuisCode(String? code) => switch (code) {
      'pointe' => ContexteService.pointe,
      'soiree' => ContexteService.soiree,
      'midi_semaine' => ContexteService.midiSemaine,
      'calme' => ContexteService.calme,
      _ => ContexteService.normal,
    };

/// Article associé proposé en combiné avec la suggestion principale.
/// (Conservé pour compatibilité : 2e article d'un combo.)
class SuggestionComboItem extends Equatable {
  const SuggestionComboItem({
    required this.produitId,
    required this.nom,
    required this.prix,
    this.famille = FamilleArticle.autre,
  });

  final String produitId;
  final String nom;
  final int prix;
  final FamilleArticle famille;

  @override
  List<Object?> get props => [produitId, nom, prix, famille];
}

/// Combiné intelligent (plat + accompagnement + boisson, ou duo).
/// Vendu au prix normal (aucune remise client). Vérifié côté serveur : stock
/// de chaque article, marge nette > marge minimale après commission.
class SuggestionCombo extends Equatable {
  const SuggestionCombo({
    required this.items,
    required this.repasComplet,
    required this.prixTotal,
    required this.commissionFcfa,
    this.tauxConversionPercent = 0,
  });

  /// Articles à ajouter (le plat déclencheur est déjà au panier).
  final List<SuggestionComboItem> items;

  /// true = plat + accompagnement + boisson ; false = duo (2 articles).
  final bool repasComplet;
  /// Prix des articles ajoutés (prix normal).
  final int prixTotal;

  /// Commission dédiée de la serveuse sur le combo.
  final int commissionFcfa;
  final int tauxConversionPercent;

  @override
  List<Object?> get props =>
      [items, repasComplet, prixTotal, commissionFcfa, tauxConversionPercent];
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
    this.famille = FamilleArticle.autre,
    this.declencheurId,
    this.declencheurNom,
    this.declencheurFamille = FamilleArticle.autre,
    this.contexte = ContexteService.normal,
    this.tauxConversionPercent = 0,
    this.boostMotif,
    this.combo,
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

  /// Montant de commission calculé côté serveur (FCFA), déjà plafonné par
  /// la marge. Pour un combo : commission du combo entier.
  final int commissionMontantFcfa;

  /// Article associé à proposer en duo (compatibilité).
  final SuggestionComboItem? comboItem;

  final FamilleArticle famille;

  /// Article du panier qui a déclenché la suggestion (dernier ajouté).
  final String? declencheurId;
  final String? declencheurNom;
  final FamilleArticle declencheurFamille;
  final ContexteService contexte;

  /// Taux d'encaissement réel appris (lissé) pour cette paire, en %.
  final int tauxConversionPercent;

  /// Motif du boost manager actif (marge, nouveau, destockage…).
  final String? boostMotif;

  /// Combiné intelligent proposé (null = article seul).
  final SuggestionCombo? combo;

  bool get aCommission => commissionMontantFcfa > 0 || commissionPercent > 0;
  bool get aCombo => combo != null || comboItem != null;

  int get commissionEffective => commissionMontantFcfa > 0
      ? commissionMontantFcfa
      : (prix * commissionPercent / 100).round();

  /// Phrase naturelle prête à être prononcée par la serveuse au client.
  String get phraseAccroche => AccrocheOrale.generer(this);

  @override
  List<Object?> get props => [
        produitId, nom, prix, activiteId, activiteNom, imageUrl,
        raisonLabel, source, regleId, commissionPercent, commissionMontantFcfa,
        comboItem, famille, declencheurId, contexte, tauxConversionPercent,
        boostMotif, combo,
      ];
}

/// Suggestion acceptée par la serveuse, en attente d'enregistrement.
/// Stockée dans [suggestionsAccepteesProvider] jusqu'au submit de la commande.
/// Les montants de commission sont recalculés par le serveur : ceux-ci ne
/// servent qu'à l'affichage.
class SuggestionAcceptee extends Equatable {
  const SuggestionAcceptee({
    required this.produitId,
    this.regleId,
    this.commissionPercent = 0,
    this.commissionMontantFcfa = 0,
    this.declencheurId,
    this.comboGroupe,
  });

  final String produitId;
  final String? regleId;
  final double commissionPercent;
  final int commissionMontantFcfa;
  final String? declencheurId;

  /// Identifiant commun aux articles d'un même combiné.
  final String? comboGroupe;

  SuggestionAcceptee sansCombo() => SuggestionAcceptee(
        produitId: produitId,
        regleId: regleId,
        commissionPercent: commissionPercent,
        commissionMontantFcfa: commissionMontantFcfa,
        declencheurId: declencheurId,
      );

  Map<String, dynamic> versJson() => {
        'produit_id': produitId,
        if (regleId != null) 'regle_id': regleId,
        if (declencheurId != null) 'declencheur_id': declencheurId,
        if (comboGroupe != null) 'combo_groupe': comboGroupe,
      };

  @override
  List<Object?> get props =>
      [produitId, regleId, commissionPercent, commissionMontantFcfa, declencheurId, comboGroupe];
}

/// Réponse brute du moteur : une suggestion, rien, ou « groupe témoin A/B »
/// (la commande ne doit recevoir aucune suggestion, pour mesurer l'impact).
class ResultatMoteurSuggestion extends Equatable {
  const ResultatMoteurSuggestion({this.suggestion, this.groupeControle = false});

  static const aucune = ResultatMoteurSuggestion();
  static const controle = ResultatMoteurSuggestion(groupeControle: true);

  final SuggestionProduit? suggestion;
  final bool groupeControle;

  @override
  List<Object?> get props => [suggestion, groupeControle];
}

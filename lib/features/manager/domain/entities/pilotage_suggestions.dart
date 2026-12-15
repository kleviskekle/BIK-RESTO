import 'package:equatable/equatable.dart';

int _i(Object? v) => v == null ? 0 : (v as num).round();
double _d(Object? v) => v == null ? 0 : (v as num).toDouble();

/// Tableau de bord « Ventes suggérées » (RPC tableau_ventes_suggerees).
class TableauVentesSuggerees extends Equatable {
  const TableauVentesSuggerees({
    required this.nbAffiches,
    required this.nbAffichesCombo,
    required this.nbRefus,
    required this.nbAcceptees,
    required this.nbEncaissees,
    required this.nbAnnulees,
    required this.nbCombosEncaisses,
    required this.caAdditionnelCfa,
    required this.caTotalCfa,
    required this.commissionsAttenteCfa,
    required this.commissionsVerseesCfa,
    required this.panierMoyenAvec,
    required this.panierMoyenSans,
    required this.nbCmdAvec,
    required this.nbCmdSans,
    required this.panierMoyenTest,
    required this.panierMoyenControle,
    required this.nbCmdTest,
    required this.nbCmdControle,
    required this.tauxAcceptationPercent,
    required this.tauxEncaissementPercent,
    required this.partCaSuggestionsPercent,
    required this.upliftAbPercent,
    required this.parTranche,
    required this.topPaires,
    required this.topEmployes,
  });

  factory TableauVentesSuggerees.depuisJson(Map<String, dynamic> j) {
    final k = Map<String, dynamic>.from(j['kpi'] as Map? ?? const {});
    List<Map<String, dynamic>> l(String c) =>
        ((j[c] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return TableauVentesSuggerees(
      nbAffiches: _i(k['nb_affiches']),
      nbAffichesCombo: _i(k['nb_affiches_combo']),
      nbRefus: _i(k['nb_refus']),
      nbAcceptees: _i(k['nb_acceptees']),
      nbEncaissees: _i(k['nb_encaissees']),
      nbAnnulees: _i(k['nb_annulees']),
      nbCombosEncaisses: _i(k['nb_combos_encaisses']),
      caAdditionnelCfa: _i(k['ca_additionnel_cfa']),
      caTotalCfa: _i(k['ca_total_cfa']),
      commissionsAttenteCfa: _i(k['commissions_attente_cfa']),
      commissionsVerseesCfa: _i(k['commissions_versees_cfa']),
      panierMoyenAvec: _i(k['panier_moyen_avec']),
      panierMoyenSans: _i(k['panier_moyen_sans']),
      nbCmdAvec: _i(k['nb_cmd_avec']),
      nbCmdSans: _i(k['nb_cmd_sans']),
      panierMoyenTest: _i(k['panier_moyen_test']),
      panierMoyenControle: _i(k['panier_moyen_controle']),
      nbCmdTest: _i(k['nb_cmd_test']),
      nbCmdControle: _i(k['nb_cmd_controle']),
      tauxAcceptationPercent: _d(k['taux_acceptation_percent']),
      tauxEncaissementPercent: _d(k['taux_encaissement_percent']),
      partCaSuggestionsPercent: _d(k['part_ca_suggestions_percent']),
      upliftAbPercent: k['uplift_ab_percent'] == null ? null : _d(k['uplift_ab_percent']),
      parTranche: l('par_tranche')
          .map((m) => PerfTranche(
                tranche: _i(m['tranche']),
                affiches: _i(m['affiches']),
                encaissees: _i(m['encaissees']),
                tauxPercent: _d(m['taux_percent']),
              ))
          .toList(),
      topPaires: l('top_paires')
          .map((m) => PerfPaire(
                declencheurNom: '${m['declencheur_nom'] ?? '—'}',
                produitNom: '${m['produit_nom'] ?? ''}',
                affiches: _i(m['affiches']),
                refus: _i(m['refus']),
                encaissees: _i(m['encaissees']),
                tauxPercent: _d(m['taux_percent']),
              ))
          .toList(),
      topEmployes: l('top_employes')
          .map((m) => PerfEmploye(
                nom: '${m['employe_nom'] ?? ''}'.trim(),
                affiches: _i(m['affiches']),
                encaissees: _i(m['encaissees']),
                ventesCfa: _i(m['ventes_cfa']),
                commissionsCfa: _i(m['commissions_cfa']),
              ))
          .toList(),
    );
  }

  final int nbAffiches;
  final int nbAffichesCombo;
  final int nbRefus;
  final int nbAcceptees;
  final int nbEncaissees;
  final int nbAnnulees;
  final int nbCombosEncaisses;
  final int caAdditionnelCfa;
  final int caTotalCfa;
  final int commissionsAttenteCfa;
  final int commissionsVerseesCfa;
  final int panierMoyenAvec;
  final int panierMoyenSans;
  final int nbCmdAvec;
  final int nbCmdSans;
  final int panierMoyenTest;
  final int panierMoyenControle;
  final int nbCmdTest;
  final int nbCmdControle;
  final double tauxAcceptationPercent;
  final double tauxEncaissementPercent;
  final double partCaSuggestionsPercent;

  /// Écart de panier moyen groupe test vs groupe témoin (null si < 5 témoins).
  final double? upliftAbPercent;
  final List<PerfTranche> parTranche;
  final List<PerfPaire> topPaires;
  final List<PerfEmploye> topEmployes;

  @override
  List<Object?> get props => [
        nbAffiches, nbAcceptees, nbEncaissees, nbAnnulees, caAdditionnelCfa,
        caTotalCfa, commissionsAttenteCfa, commissionsVerseesCfa, panierMoyenAvec,
        panierMoyenSans, panierMoyenTest, panierMoyenControle, upliftAbPercent,
        parTranche, topPaires, topEmployes,
      ];
}

class PerfTranche extends Equatable {
  const PerfTranche({
    required this.tranche,
    required this.affiches,
    required this.encaissees,
    required this.tauxPercent,
  });
  final int tranche;
  final int affiches;
  final int encaissees;
  final double tauxPercent;

  String get libelle => switch (tranche) {
        0 => 'Matin (< 11 h)',
        1 => 'Midi (11–15 h)',
        2 => 'Après-midi (15–18 h)',
        3 => 'Soirée (18–22 h)',
        _ => 'Nuit (≥ 22 h)',
      };

  @override
  List<Object?> get props => [tranche, affiches, encaissees, tauxPercent];
}

class PerfPaire extends Equatable {
  const PerfPaire({
    required this.declencheurNom,
    required this.produitNom,
    required this.affiches,
    required this.refus,
    required this.encaissees,
    required this.tauxPercent,
  });
  final String declencheurNom;
  final String produitNom;
  final int affiches;
  final int refus;
  final int encaissees;
  final double tauxPercent;

  @override
  List<Object?> get props => [declencheurNom, produitNom, affiches, refus, encaissees, tauxPercent];
}

class PerfEmploye extends Equatable {
  const PerfEmploye({
    required this.nom,
    required this.affiches,
    required this.encaissees,
    required this.ventesCfa,
    required this.commissionsCfa,
  });
  final String nom;
  final int affiches;
  final int encaissees;
  final int ventesCfa;
  final int commissionsCfa;

  @override
  List<Object?> get props => [nom, affiches, encaissees, ventesCfa, commissionsCfa];
}

/// Réglages du moteur (table suggestion_parametres).
class ParametresSuggestion extends Equatable {
  const ParametresSuggestion({
    required this.objectifJournalierCfa,
    required this.abControlePercent,
    required this.comboCommissionPercent,
    required this.commissionDefautPercent,
    required this.margeMinCfa,
    required this.tauxCoutDefautPercent,
    required this.combosActifs,
  });

  factory ParametresSuggestion.depuisJson(Map<String, dynamic> j) => ParametresSuggestion(
        objectifJournalierCfa: _i(j['objectif_journalier_cfa']),
        abControlePercent: _i(j['ab_controle_percent']),
        comboCommissionPercent: _d(j['combo_commission_percent']),
        commissionDefautPercent: _d(j['commission_defaut_percent']),
        margeMinCfa: _i(j['marge_min_cfa']),
        tauxCoutDefautPercent: _i(j['taux_cout_defaut_percent']),
        combosActifs: j['combos_actifs'] as bool? ?? true,
      );

  final int objectifJournalierCfa;
  final int abControlePercent;
  final double comboCommissionPercent;
  final double commissionDefautPercent;
  final int margeMinCfa;
  final int tauxCoutDefautPercent;
  final bool combosActifs;

  Map<String, dynamic> versJson() => {
        'objectif_journalier_cfa': objectifJournalierCfa,
        'ab_controle_percent': abControlePercent,
        'combo_commission_percent': comboCommissionPercent,
        'commission_defaut_percent': commissionDefautPercent,
        'marge_min_cfa': margeMinCfa,
        'taux_cout_defaut_percent': tauxCoutDefautPercent,
        'combos_actifs': combosActifs,
      };

  ParametresSuggestion copierAvec({
    int? objectifJournalierCfa,
    int? abControlePercent,
    double? comboCommissionPercent,
    double? commissionDefautPercent,
    int? margeMinCfa,
    int? tauxCoutDefautPercent,
    bool? combosActifs,
  }) =>
      ParametresSuggestion(
        objectifJournalierCfa: objectifJournalierCfa ?? this.objectifJournalierCfa,
        abControlePercent: abControlePercent ?? this.abControlePercent,
        comboCommissionPercent: comboCommissionPercent ?? this.comboCommissionPercent,
        commissionDefautPercent: commissionDefautPercent ?? this.commissionDefautPercent,
        margeMinCfa: margeMinCfa ?? this.margeMinCfa,
        tauxCoutDefautPercent: tauxCoutDefautPercent ?? this.tauxCoutDefautPercent,
        combosActifs: combosActifs ?? this.combosActifs,
      );

  @override
  List<Object?> get props => [
        objectifJournalierCfa, abControlePercent, comboCommissionPercent,
        commissionDefautPercent, margeMinCfa, tauxCoutDefautPercent, combosActifs,
      ];
}

/// Boost temporaire de commission / priorité sur un article.
class BoostSuggestion extends Equatable {
  const BoostSuggestion({
    required this.id,
    required this.produitId,
    required this.produitNom,
    required this.prix,
    required this.margeCfa,
    required this.stock,
    required this.motif,
    required this.bonusPercent,
    required this.bonusCfa,
    required this.fin,
    required this.actif,
  });

  factory BoostSuggestion.depuisJson(Map<String, dynamic> j) => BoostSuggestion(
        id: '${j['id']}',
        produitId: '${j['produit_id']}',
        produitNom: '${j['produit_nom'] ?? ''}',
        prix: _i(j['prix']),
        margeCfa: _i(j['marge_cfa']),
        stock: j['stock'] == null ? null : _i(j['stock']),
        motif: '${j['motif'] ?? 'autre'}',
        bonusPercent: _d(j['commission_bonus_percent']),
        bonusCfa: _i(j['commission_bonus_cfa']),
        fin: DateTime.parse('${j['fin']}').toLocal(),
        actif: j['actif'] as bool? ?? false,
      );

  final String id;
  final String produitId;
  final String produitNom;
  final int prix;
  final int margeCfa;
  final int? stock;
  final String motif;
  final double bonusPercent;
  final int bonusCfa;
  final DateTime fin;
  final bool actif;

  String get motifLibelle => switch (motif) {
        'marge' => 'Forte marge',
        'nouveau' => 'Nouveauté',
        'destockage' => 'Déstockage',
        _ => 'Autre',
      };

  @override
  List<Object?> get props => [id, produitId, motif, bonusPercent, bonusCfa, fin, actif];
}

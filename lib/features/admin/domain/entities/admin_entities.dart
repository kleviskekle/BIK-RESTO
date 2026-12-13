import 'package:equatable/equatable.dart';

class ActiviteRef extends Equatable {
  const ActiviteRef(this.id, this.nom);

  final String id;
  final String nom;

  @override
  List<Object?> get props => [id, nom];
}

class Etablissement extends Equatable {
  const Etablissement({required this.id, required this.nom, required this.activites, this.actif = true});

  final String id;
  final String nom;
  final List<ActiviteRef> activites;
  final bool actif;

  @override
  List<Object?> get props => [id, nom, activites, actif];
}

/// Configuration de la période d'analyse (raccourci ou plage libre).
class ConfigPeriode {
  const ConfigPeriode({
    required this.debut,
    required this.fin,
    this.debutComp,
    this.finComp,
    this.libelle,
  });

  final DateTime debut;
  final DateTime fin;

  /// Début de la période de comparaison (null = période précédente auto).
  final DateTime? debutComp;

  /// Fin de la période de comparaison (null = période précédente auto).
  final DateTime? finComp;

  /// Libellé court affiché dans les chips (ex. « 1 mois »).
  final String? libelle;

  /// Crée une période « derniers [n] jours » à partir d'aujourd'hui.
  static ConfigPeriode jours(int n, {String? libelle}) {
    final auj = DateTime.now();
    final fin = DateTime(auj.year, auj.month, auj.day);
    final debut = fin.subtract(Duration(days: n - 1));
    return ConfigPeriode(debut: debut, fin: fin, libelle: libelle);
  }

  int get dureeJours => fin.difference(debut).inDays + 1;

  /// Granularité du graphique selon la durée de la période.
  String get granularite {
    final d = dureeJours;
    if (d <= 60) return 'jour';
    if (d <= 180) return 'semaine';
    if (d <= 1095) return 'mois';
    return 'trimestre';
  }
}

/// Montant d'un jour (historique ou prévision).
class PointJour extends Equatable {
  const PointJour(this.jour, this.montant);

  final DateTime jour;
  final int montant;

  @override
  List<Object?> get props => [jour, montant];
}

/// Évolution en % par rapport à la période précédente (null si pas de base).
int? evolution(int actuel, int precedent) =>
    precedent == 0 ? null : ((actuel - precedent) * 100 / precedent).round();

class PerformanceActivite extends Equatable {
  const PerformanceActivite({
    required this.activite,
    required this.ca,
    required this.caPrecedent,
    required this.articles,
    required this.charges,
  });

  final String activite;
  final int ca;
  final int caPrecedent;
  final int articles;

  /// Charges affectées à cette activité sur la période.
  final int charges;

  int get marge => ca - charges;
  int? get evolutionPct => evolution(ca, caPrecedent);

  @override
  List<Object?> get props => [activite, ca, caPrecedent, articles, charges];
}

class Performance extends Equatable {
  const Performance({
    required this.jours,
    required this.ca,
    required this.caPrecedent,
    required this.charges,
    this.chargesPrecedent = 0,
    required this.chargesNonAffectees,
    required this.activites,
    required this.parJour,
    this.debutComp,
    this.finComp,
  });

  final int jours;
  final int ca;
  final int caPrecedent;

  /// Toutes les charges échues sur la période (affectées ou non).
  final int charges;

  /// Charges de la période de comparaison (0 si non disponible).
  final int chargesPrecedent;
  final int chargesNonAffectees;
  final List<PerformanceActivite> activites;
  final List<PointJour> parJour;

  /// Bornes de la période de comparaison (null = période précédente auto).
  final DateTime? debutComp;
  final DateTime? finComp;

  int get resultat => ca - charges;
  int get resultatPrecedent => caPrecedent - chargesPrecedent;
  int? get evolutionPct => evolution(ca, caPrecedent);
  int? get evolutionChargesPct =>
      chargesPrecedent > 0 ? evolution(charges, chargesPrecedent) : null;
  int? get evolutionResultatPct =>
      chargesPrecedent > 0 || caPrecedent > 0
          ? evolution(resultat, resultatPrecedent)
          : null;

  @override
  List<Object?> get props => [
        jours, ca, caPrecedent, charges, chargesPrecedent,
        chargesNonAffectees, activites, parJour, debutComp, finComp,
      ];
}

/// Valeurs de `depenses.categorie` (contrainte depenses_categorie_check).
enum CategorieCharge {
  loyer('loyer', 'Loyer'),
  salaire('salaire', 'Salaires'),
  electricite('electricite', 'Électricité'),
  impot('impot', 'Impôts'),
  achatStock('achat_stock', 'Achat de stock'),
  autre('autre', 'Autre');

  const CategorieCharge(this.code, this.libelle);

  final String code;
  final String libelle;

  static CategorieCharge depuisCode(String? code) =>
      values.firstWhere((c) => c.code == code, orElse: () => CategorieCharge.autre);
}

class Charge extends Equatable {
  const Charge({
    this.id,
    required this.restaurantId,
    this.restaurant,
    this.activiteId,
    this.activite,
    required this.categorie,
    required this.libelle,
    required this.montant,
    this.dateEcheance,
    this.estPaye = false,
  });

  /// null pour une nouvelle charge.
  final String? id;
  final String restaurantId;
  final String? restaurant;
  final String? activiteId;
  final String? activite;
  final CategorieCharge categorie;
  final String libelle;
  final int montant;
  final DateTime? dateEcheance;
  final bool estPaye;

  bool enRetard(DateTime aujourdhui) =>
      !estPaye &&
      dateEcheance != null &&
      dateEcheance!.isBefore(DateTime(aujourdhui.year, aujourdhui.month, aujourdhui.day));

  @override
  List<Object?> get props => [
        id,
        restaurantId,
        restaurant,
        activiteId,
        activite,
        categorie,
        libelle,
        montant,
        dateEcheance,
        estPaye
      ];
}

class Previsions extends Equatable {
  const Previsions({
    required this.echeance,
    required this.moyenneJour,
    required this.joursHistorique,
    required this.semaine,
    required this.moisRealise,
    required this.moisPrevu,
    required this.ventesAvantEcheance,
    required this.chargesAvantEcheance,
    required this.chargesAPayer,
  });

  /// Prochain 5 du mois.
  final DateTime echeance;
  final int moyenneJour;

  /// Jours avec des ventes parmi les 28 derniers (fiabilité de la prévision).
  final int joursHistorique;
  final List<PointJour> semaine;
  final int moisRealise;
  final int moisPrevu;
  final int ventesAvantEcheance;
  final int chargesAvantEcheance;
  final List<Charge> chargesAPayer;

  /// Solde prévu à l'échéance (négatif = les ventes ne couvrent pas les charges).
  int get soldeAvantEcheance => ventesAvantEcheance - chargesAvantEcheance;

  bool get historiqueFaible => joursHistorique < 7;

  @override
  List<Object?> get props => [
        echeance,
        moyenneJour,
        joursHistorique,
        semaine,
        moisRealise,
        moisPrevu,
        ventesAvantEcheance,
        chargesAvantEcheance,
        chargesAPayer,
      ];
}

class VersementEpargne extends Equatable {
  const VersementEpargne({
    required this.id,
    required this.montant,
    required this.motif,
    required this.date,
    required this.restaurant,
  });

  final String id;
  final int montant;
  final String? motif;
  final DateTime date;
  final String restaurant;

  @override
  List<Object?> get props => [id, montant, motif, date, restaurant];
}

class PlanEpargne extends Equatable {
  const PlanEpargne({
    required this.echeance,
    required this.jours,
    required this.taux,
    required this.ventesPrevues,
    required this.chargesAPayer,
    required this.achatsStockEstimes,
    required this.reserveSecurite,
    required this.capacite,
    required this.epargneConseillee,
    required this.semaines,
    required this.versementHebdo,
    required this.epargneMois,
    required this.epargneTotale,
    required this.historique,
  });

  final DateTime echeance;
  final int jours;
  final int taux;
  final int ventesPrevues;
  final int chargesAPayer;
  final int achatsStockEstimes;
  final int reserveSecurite;

  /// Ventes prévues - charges - achats - réserve. Négatif = déficit prévu.
  final int capacite;
  final int epargneConseillee;
  final int semaines;
  final int versementHebdo;
  final int epargneMois;
  final int epargneTotale;
  final List<VersementEpargne> historique;

  bool get deficit => capacite < 0;

  @override
  List<Object?> get props => [
        echeance,
        jours,
        taux,
        ventesPrevues,
        chargesAPayer,
        achatsStockEstimes,
        reserveSecurite,
        capacite,
        epargneConseillee,
        semaines,
        versementHebdo,
        epargneMois,
        epargneTotale,
        historique,
      ];
}

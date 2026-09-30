import 'package:equatable/equatable.dart';

/// Filtres temporels de la page Bénéfices & Marges.
enum PeriodeBenefices {
  aujourdhui('Aujourd\'hui'),
  semaine('Cette semaine'),
  mois('Ce mois'),
  annee('Cette année');

  const PeriodeBenefices(this.libelle);
  final String libelle;

  /// [debut] inclus, [fin] exclue (heure locale → UTC géré à l'appel).
  (DateTime, DateTime) plage(DateTime maintenant) {
    final j = DateTime(maintenant.year, maintenant.month, maintenant.day);
    return switch (this) {
      PeriodeBenefices.aujourdhui => (j, j.add(const Duration(days: 1))),
      PeriodeBenefices.semaine => () {
          final lundi = j.subtract(Duration(days: j.weekday - 1));
          return (lundi, lundi.add(const Duration(days: 7)));
        }(),
      PeriodeBenefices.mois => (
          DateTime(j.year, j.month),
          DateTime(j.year, j.month + 1),
        ),
      PeriodeBenefices.annee => (
          DateTime(j.year),
          DateTime(j.year + 1),
        ),
    };
  }
}

/// KPIs globaux de la période.
class ResumeBenefices extends Equatable {
  const ResumeBenefices({
    required this.caTotal,
    required this.coutTotal,
    required this.beneficeTotal,
    required this.margeMoyenne,
  });

  final int caTotal;
  final int coutTotal;
  final int beneficeTotal;

  /// Marge brute moyenne en % (0 si pas de CA).
  final int margeMoyenne;

  bool get aucunPrixAchat => coutTotal == 0 && caTotal > 0;

  @override
  List<Object?> get props => [caTotal, coutTotal, beneficeTotal, margeMoyenne];
}

/// Bénéfice pour un produit sur la période.
class BeneficeProduit extends Equatable {
  const BeneficeProduit({
    required this.produit,
    required this.categorie,
    required this.poste,
    required this.quantite,
    required this.ca,
    required this.cout,
    required this.benefice,
    required this.margePct,
  });

  final String produit;
  final String categorie;
  final String poste;
  final int quantite;
  final int ca;
  final int cout;
  final int benefice;
  final int margePct;

  int get prixVenteUnitaire => quantite == 0 ? 0 : (ca / quantite).round();
  int get prixAchatUnitaire => quantite == 0 ? 0 : (cout / quantite).round();

  @override
  List<Object?> get props =>
      [produit, categorie, poste, quantite, ca, cout, benefice, margePct];
}

/// Bénéfice agrégé pour une catégorie sur la période.
class BeneficeCategorie extends Equatable {
  const BeneficeCategorie({
    required this.categorie,
    required this.poste,
    required this.quantite,
    required this.ca,
    required this.cout,
    required this.benefice,
    required this.margePct,
    required this.nbProduits,
  });

  final String categorie;
  final String poste;
  final int quantite;
  final int ca;
  final int cout;
  final int benefice;
  final int margePct;
  final int nbProduits;

  @override
  List<Object?> get props =>
      [categorie, poste, quantite, ca, cout, benefice, margePct, nbProduits];
}

/// Bénéfices nets + achats réels + CA pour jour / mois / année.
/// Source : RPC stats_financieres_periodes().
class TotauxFinanciers {
  const TotauxFinanciers({
    required this.beneficeJour,
    required this.beneficeMois,
    required this.beneficeAnnee,
    required this.achatsJour,
    required this.achatsMois,
    required this.achatsAnnee,
    this.caJour = 0,
    this.caMois = 0,
    this.caAnnee = 0,
  });

  final int beneficeJour;
  final int beneficeMois;
  final int beneficeAnnee;
  final int achatsJour;
  final int achatsMois;
  final int achatsAnnee;
  final int caJour;
  final int caMois;
  final int caAnnee;

  int get soldeJour  => caJour  - achatsJour;
  int get soldeMois  => caMois  - achatsMois;
  int get soldeAnnee => caAnnee - achatsAnnee;
}

/// Résultat complet de analyse_benefices().
class AnalyseBenefices extends Equatable {
  const AnalyseBenefices({
    required this.resume,
    required this.parProduit,
    required this.parCategorie,
  });

  final ResumeBenefices resume;
  final List<BeneficeProduit> parProduit;
  final List<BeneficeCategorie> parCategorie;

  /// Catégories disponibles dans les résultats.
  List<String> get categories => parCategorie.map((c) => c.categorie).toList();

  /// Produits filtrés par catégorie (null = tous).
  List<BeneficeProduit> produitsParCategorie(String? categorie) => categorie == null
      ? parProduit
      : parProduit.where((p) => p.categorie == categorie).toList();

  @override
  List<Object?> get props => [resume, parProduit, parCategorie];
}

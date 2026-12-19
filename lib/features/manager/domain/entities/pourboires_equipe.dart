import 'package:equatable/equatable.dart';

int _int(Object? v) => (v as num?)?.round() ?? 0;

/// Pourboire d'une serveuse, vu par le manager.
class PourboireServeuse extends Equatable {
  const PourboireServeuse({
    required this.id,
    required this.nom,
    required this.actif,
    required this.solde,
    required this.jourFcfa,
    required this.produitsJour,
    required this.semaineFcfa,
    required this.totalPayeFcfa,
    this.dernierPaiementLe,
  });

  factory PourboireServeuse.depuisJson(Map<String, dynamic> j) => PourboireServeuse(
        id: j['id'] as String,
        nom: (j['nom'] as String?) ?? '',
        actif: (j['actif'] as bool?) ?? true,
        solde: _int(j['solde']),
        jourFcfa: _int(j['jour_cfa']),
        produitsJour: _int(j['produits_jour']),
        semaineFcfa: _int(j['semaine_cfa']),
        totalPayeFcfa: _int(j['total_paye_cfa']),
        dernierPaiementLe: DateTime.tryParse(j['dernier_paiement_le'] as String? ?? '')?.toLocal(),
      );

  final String id;
  final String nom;
  final bool actif;

  /// Reste à remettre à la serveuse.
  final int solde;
  final int jourFcfa;
  final int produitsJour;

  /// Gagné sur les 7 derniers jours (aujourd'hui compris).
  final int semaineFcfa;
  final int totalPayeFcfa;
  final DateTime? dernierPaiementLe;

  @override
  List<Object?> get props =>
      [id, nom, actif, solde, jourFcfa, produitsJour, semaineFcfa, totalPayeFcfa, dernierPaiementLe];
}

class PourboiresEquipe extends Equatable {
  const PourboiresEquipe({
    required this.montantParProduit,
    required this.serveuses,
    this.palierProduits = 0,
    this.montantAuDela = 0,
  });

  factory PourboiresEquipe.depuisJson(Map<String, dynamic> j) => PourboiresEquipe(
        montantParProduit: _int(j['montant_par_produit_cfa']),
        palierProduits: _int(j['palier_produits']),
        montantAuDela: _int(j['montant_au_dela_cfa']),
        serveuses: ((j['serveuses'] as List?) ?? const [])
            .map((e) => PourboireServeuse.depuisJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  /// Montant crédité par produit vendu (0 = désactivé).
  final int montantParProduit;
  final List<PourboireServeuse> serveuses;

  /// Produits du jour à partir desquels chaque produit rapporte
  /// [montantAuDela] (0 = pas de palier).
  final int palierProduits;
  final int montantAuDela;

  bool get aPalier => palierProduits > 0 && montantAuDela > 0;

  int get totalSolde => serveuses.fold(0, (s, e) => s + e.solde);
  int get totalJour => serveuses.fold(0, (s, e) => s + e.jourFcfa);

  @override
  List<Object?> get props => [montantParProduit, serveuses, palierProduits, montantAuDela];
}

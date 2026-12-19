import 'package:equatable/equatable.dart';

int _int(Object? v) => (v as num?)?.round() ?? 0;

DateTime _date(Object? v) => DateTime.tryParse(v as String? ?? '') ?? DateTime.now();

/// Paie d'une serveuse pour une semaine (lundi -> dimanche) : pourboires et
/// commissions du Menu Top gagnés, déjà remis, reste à payer (migration 083).
class PaieServeuse extends Equatable {
  const PaieServeuse({
    required this.id,
    required this.nom,
    required this.actif,
    required this.pourboiresFcfa,
    required this.produits,
    required this.commissionsFcfa,
    required this.nbCommissions,
    required this.ajustementsFcfa,
    required this.duSemaineFcfa,
    required this.remisPourboireFcfa,
    required this.remisCommissionFcfa,
    required this.remisSemaineFcfa,
    required this.resteFinSemaineFcfa,
    required this.soldePourboireFcfa,
    required this.soldeCommissionFcfa,
    required this.resteAPayerFcfa,
    this.dernierPaiementLe,
  });

  factory PaieServeuse.depuisJson(Map<String, dynamic> j) => PaieServeuse(
        id: j['id'] as String,
        nom: (j['nom'] as String?) ?? '',
        actif: (j['actif'] as bool?) ?? true,
        pourboiresFcfa: _int(j['pourboires_cfa']),
        produits: _int(j['produits']),
        commissionsFcfa: _int(j['commissions_cfa']),
        nbCommissions: _int(j['nb_commissions']),
        ajustementsFcfa: _int(j['ajustements_cfa']),
        duSemaineFcfa: _int(j['du_semaine_cfa']),
        remisPourboireFcfa: _int(j['remis_pourboire_cfa']),
        remisCommissionFcfa: _int(j['remis_commission_cfa']),
        remisSemaineFcfa: _int(j['remis_semaine_cfa']),
        resteFinSemaineFcfa: _int(j['reste_fin_semaine_cfa']),
        soldePourboireFcfa: _int(j['solde_pourboire_cfa']),
        soldeCommissionFcfa: _int(j['solde_commission_cfa']),
        resteAPayerFcfa: _int(j['reste_a_payer_cfa']),
        dernierPaiementLe: DateTime.tryParse(j['dernier_paiement_le'] as String? ?? '')?.toLocal(),
      );

  final String id;
  final String nom;
  final bool actif;

  /// Gagné dans la semaine (net des annulations / extournes).
  final int pourboiresFcfa;
  final int produits;
  final int commissionsFcfa;
  final int nbCommissions;
  final int ajustementsFcfa;
  final int duSemaineFcfa;

  /// Remis dans la semaine.
  final int remisPourboireFcfa;
  final int remisCommissionFcfa;
  final int remisSemaineFcfa;

  /// Reste dû à la fin de la semaine affichée (tout l'historique compris).
  final int resteFinSemaineFcfa;

  /// Reste dû aujourd'hui, par portefeuille et au total.
  final int soldePourboireFcfa;
  final int soldeCommissionFcfa;
  final int resteAPayerFcfa;
  final DateTime? dernierPaiementLe;

  /// Il y a quelque chose à remettre (au moins un des deux portefeuilles).
  bool get aPayer => soldePourboireFcfa > 0 || soldeCommissionFcfa > 0;

  @override
  List<Object?> get props => [
        id, nom, actif, pourboiresFcfa, produits, commissionsFcfa, nbCommissions,
        ajustementsFcfa, duSemaineFcfa, remisPourboireFcfa, remisCommissionFcfa,
        remisSemaineFcfa, resteFinSemaineFcfa, soldePourboireFcfa, soldeCommissionFcfa,
        resteAPayerFcfa, dernierPaiementLe,
      ];
}

/// Totaux d'équipe d'une semaine passée (navigation).
class SemainePaie extends Equatable {
  const SemainePaie({required this.debut, required this.duFcfa, required this.remisFcfa});

  factory SemainePaie.depuisJson(Map<String, dynamic> j) => SemainePaie(
        debut: _date(j['debut']),
        duFcfa: _int(j['du_cfa']),
        remisFcfa: _int(j['remis_cfa']),
      );

  final DateTime debut;
  final int duFcfa;
  final int remisFcfa;

  @override
  List<Object?> get props => [debut, duFcfa, remisFcfa];
}

class PaieServeuses extends Equatable {
  const PaieServeuses({
    required this.debut,
    required this.fin,
    required this.enCours,
    required this.duSemaineFcfa,
    required this.remisSemaineFcfa,
    required this.resteFinSemaineFcfa,
    required this.resteAPayerFcfa,
    required this.serveuses,
    required this.historique,
  });

  factory PaieServeuses.depuisJson(Map<String, dynamic> j) {
    final semaine = Map<String, dynamic>.from((j['semaine'] as Map?) ?? const {});
    final totaux = Map<String, dynamic>.from((j['totaux'] as Map?) ?? const {});
    return PaieServeuses(
      debut: _date(semaine['debut']),
      fin: _date(semaine['fin']),
      enCours: (semaine['en_cours'] as bool?) ?? false,
      duSemaineFcfa: _int(totaux['du_semaine_cfa']),
      remisSemaineFcfa: _int(totaux['remis_semaine_cfa']),
      resteFinSemaineFcfa: _int(totaux['reste_fin_semaine_cfa']),
      resteAPayerFcfa: _int(totaux['reste_a_payer_cfa']),
      serveuses: ((j['serveuses'] as List?) ?? const [])
          .map((e) => PaieServeuse.depuisJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      historique: ((j['historique'] as List?) ?? const [])
          .map((e) => SemainePaie.depuisJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  /// Lundi et dimanche de la semaine affichée.
  final DateTime debut;
  final DateTime fin;
  final bool enCours;
  final int duSemaineFcfa;
  final int remisSemaineFcfa;
  final int resteFinSemaineFcfa;
  final int resteAPayerFcfa;
  final List<PaieServeuse> serveuses;

  /// 8 dernières semaines, la plus récente d'abord.
  final List<SemainePaie> historique;

  @override
  List<Object?> get props => [
        debut, fin, enCours, duSemaineFcfa, remisSemaineFcfa, resteFinSemaineFcfa,
        resteAPayerFcfa, serveuses, historique,
      ];
}

/// Soldes après une remise.
class SoldesPaie extends Equatable {
  const SoldesPaie({required this.pourboireFcfa, required this.commissionFcfa, required this.resteFcfa});

  factory SoldesPaie.depuisJson(Map<String, dynamic> j) => SoldesPaie(
        pourboireFcfa: _int(j['solde_pourboire_cfa']),
        commissionFcfa: _int(j['solde_commission_cfa']),
        resteFcfa: _int(j['reste_a_payer_cfa']),
      );

  final int pourboireFcfa;
  final int commissionFcfa;
  final int resteFcfa;

  @override
  List<Object?> get props => [pourboireFcfa, commissionFcfa, resteFcfa];
}

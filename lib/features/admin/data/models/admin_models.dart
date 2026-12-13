import '../../domain/entities/admin_entities.dart';

int _fcfa(Object? v) => (v as num? ?? 0).round();

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

/// Les dates sans heure ("2026-10-05") restent au jour près.
DateTime _jour(Object? v) {
  final d = DateTime.parse(v as String);
  return DateTime(d.year, d.month, d.day);
}

List<Map<String, dynamic>> _liste(Object? v) =>
    (v as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();

abstract final class AdminModels {
  static Etablissement etablissement(Map<String, dynamic> j) => Etablissement(
        id: j['id'] as String,
        nom: j['nom'] as String,
        actif: j['actif'] as bool? ?? true,
        activites: [
          for (final a in _liste(j['activites'])) ActiviteRef(a['id'] as String, a['nom'] as String)
        ],
      );

  static List<PointJour> _points(Object? v, String cle) =>
      [for (final p in _liste(v)) PointJour(_jour(p['jour']), _fcfa(p[cle]))];

  static Performance performance(Map<String, dynamic> j) => Performance(
        jours: j['jours'] as int? ?? 30,
        ca: _fcfa(j['ca']),
        caPrecedent: _fcfa(j['ca_precedent']),
        charges: _fcfa(j['charges']),
        chargesPrecedent: _fcfa(j['charges_precedent']),
        chargesNonAffectees: _fcfa(j['charges_non_affectees']),
        activites: [
          for (final a in _liste(j['activites']))
            PerformanceActivite(
              activite: a['activite'] as String,
              ca: _fcfa(a['ca']),
              caPrecedent: _fcfa(a['ca_precedent']),
              articles: (a['articles'] as num? ?? 0).toInt(),
              charges: _fcfa(a['charges']),
            ),
        ],
        parJour: _points(j['par_jour'], 'ca'),
        debutComp: _date(j['debut_comp']),
        finComp: _date(j['fin_comp']),
      );

  static Charge charge(Map<String, dynamic> j) => Charge(
        id: j['id'] as String,
        restaurantId: j['restaurant_id'] as String? ?? '',
        restaurant: j['restaurant'] as String?,
        activiteId: j['activite_id'] as String?,
        activite: j['activite'] as String?,
        categorie: CategorieCharge.depuisCode(j['categorie'] as String?),
        libelle: j['libelle'] as String,
        montant: _fcfa(j['montant']),
        dateEcheance: j['date_echeance'] == null ? null : _jour(j['date_echeance']),
        estPaye: j['est_paye'] as bool? ?? false,
      );

  static Previsions previsions(Map<String, dynamic> j) => Previsions(
        echeance: _jour(j['echeance']),
        moyenneJour: _fcfa(j['moyenne_jour']),
        joursHistorique: (j['jours_historique'] as num? ?? 0).toInt(),
        semaine: _points(j['semaine'], 'prevu'),
        moisRealise: _fcfa(j['mois_realise']),
        moisPrevu: _fcfa(j['mois_prevu']),
        ventesAvantEcheance: _fcfa(j['ventes_avant_echeance']),
        chargesAvantEcheance: _fcfa(j['charges_avant_echeance']),
        chargesAPayer: [for (final c in _liste(j['charges_a_payer'])) charge(c)],
      );

  static PlanEpargne plan(Map<String, dynamic> j) => PlanEpargne(
        echeance: _jour(j['echeance']),
        jours: j['jours'] as int? ?? 0,
        taux: j['taux'] as int? ?? 30,
        ventesPrevues: _fcfa(j['ventes_prevues']),
        chargesAPayer: _fcfa(j['charges_a_payer']),
        achatsStockEstimes: _fcfa(j['achats_stock_estimes']),
        reserveSecurite: _fcfa(j['reserve_securite']),
        capacite: _fcfa(j['capacite']),
        epargneConseillee: _fcfa(j['epargne_conseillee']),
        semaines: j['semaines'] as int? ?? 1,
        versementHebdo: _fcfa(j['versement_hebdo']),
        epargneMois: _fcfa(j['epargne_mois']),
        epargneTotale: _fcfa(j['epargne_totale']),
        historique: [
          for (final e in _liste(j['historique']))
            VersementEpargne(
              id: e['id'] as String,
              montant: _fcfa(e['montant']),
              motif: e['motif'] as String?,
              date: _date(e['date'])!,
              restaurant: e['restaurant'] as String? ?? '',
            ),
        ],
      );
}

import 'package:equatable/equatable.dart';

/// Mise en place (migration 094) : shawarmas préparés d'avance, prêts à
/// toaster. Pourquoi l'écran cuisine propose (ou non) un lot maintenant.
enum RaisonMiseEnPlace {
  /// Il faut lancer un lot : plein écran « Démarrez N shawarmas ».
  aLancer('a_lancer'),

  /// Des shawarmas préparés depuis trop longtemps sont à retirer.
  aRetirer('a_retirer'),

  /// Le lot en cours suffit encore.
  enCours('en_cours'),

  /// Heure calme : on prépare à la commande.
  creux('creux'),

  /// Il en reste presque assez : un lot serait trop petit.
  assez('assez'),

  /// Avant l'heure de début ou après la dernière proposition.
  horsHoraires('hors_horaires'),

  /// Pas encore de ventes passées à comparer.
  sansHistorique('sans_historique'),

  /// Aucun plat rattaché à la préparation.
  sansProduits('sans_produits'),

  /// Désactivée par le gérant.
  inactive('inactive');

  const RaisonMiseEnPlace(this.code);
  final String code;

  static RaisonMiseEnPlace depuis(String? s) =>
      values.where((r) => r.code == s).firstOrNull ?? RaisonMiseEnPlace.enCours;

  /// Phrase courte pour le bandeau cuisine quand rien n'est à faire.
  String get explication => switch (this) {
        aLancer => 'Nouveau lot à lancer',
        aRetirer => 'À retirer : préparés depuis trop longtemps',
        enCours => 'Lot en cours',
        creux => 'Heure calme : préparez à la commande',
        assez => 'Il en reste assez pour l’instant',
        horsHoraires => 'Pas de mise en place à cette heure',
        sansHistorique => 'Pas encore assez de ventes pour prévoir',
        sansProduits => 'Aucun plat rattaché (réglages du gérant)',
        inactive => 'Mise en place désactivée',
      };
}

int _int(Object? v) => v == null ? 0 : (v as num).round();
int? _intOuNull(Object? v) => v == null ? null : (v as num).round();
double _double(Object? v) => v == null ? 0 : (v as num).toDouble();
DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v as String)?.toLocal();

/// « 1 shawarma », « 4 shawarmas » (nom de la préparation en minuscules).
String quantiteDe(String nom, int n) {
  final base = nom.trim().toLowerCase();
  if (n <= 1 || base.endsWith('s') || base.endsWith('x')) return '$n $base';
  return '$n ${base}s';
}

/// Lot en cours : N préparés d'un coup (+ restants repris du lot précédent).
class LotMiseEnPlace extends Equatable {
  const LotMiseEnPlace({
    required this.id,
    required this.quantite,
    this.report = 0,
    this.retires = 0,
    this.vendus = 0,
    required this.restants,
    this.lanceLe,
    this.lancePar,
    this.ageMin = 0,
    this.agePlusAncienMin = 0,
  });

  final String id;
  final int quantite;
  final int report;
  final int retires;
  final int vendus;
  final int restants;
  final DateTime? lanceLe;
  final String? lancePar;
  final int ageMin;
  final int agePlusAncienMin;

  /// Total disponible au lancement (préparés + repris).
  int get total => quantite + report;

  factory LotMiseEnPlace.depuisJson(Map<String, dynamic> j) => LotMiseEnPlace(
        id: j['id'] as String,
        quantite: _int(j['quantite']),
        report: _int(j['report']),
        retires: _int(j['retires']),
        vendus: _int(j['vendus']),
        restants: _int(j['restants']),
        lanceLe: _date(j['lance_le']),
        lancePar: j['lance_par'] as String?,
        ageMin: _int(j['age_min']),
        agePlusAncienMin: _int(j['age_plus_ancien_min']),
      );

  @override
  List<Object?> get props => [id, quantite, report, retires, vendus, restants, lanceLe, ageMin];
}

/// Ce que les ventes laissent attendre sur les prochaines minutes.
class PrevisionMiseEnPlace extends Equatable {
  const PrevisionMiseEnPlace({
    this.attendus = 0,
    this.habituel = 0,
    this.rythme = 1,
    this.vendusAujourdhui = 0,
    this.habituelACetteHeure = 0,
    this.joursCompares = 0,
    this.memesJoursCompares = 0,
  });

  /// Attendus sur l'horizon, rythme du jour compris.
  final double attendus;

  /// Attendus d'habitude (sans le rythme du jour).
  final double habituel;

  /// Aujourd'hui comparé à d'habitude à la même heure (0,6 à 1,6).
  final double rythme;
  final int vendusAujourdhui;
  final double habituelACetteHeure;
  final int joursCompares;
  final int memesJoursCompares;

  /// « Soirée plus forte que d'habitude » / « plus calme » / null.
  String? get texteRythme {
    if (rythme >= 1.15) return 'journée plus forte que d’habitude';
    if (rythme <= 0.85) return 'journée plus calme que d’habitude';
    return null;
  }

  factory PrevisionMiseEnPlace.depuisJson(Map<String, dynamic>? j) => j == null
      ? const PrevisionMiseEnPlace()
      : PrevisionMiseEnPlace(
          attendus: _double(j['attendus']),
          habituel: _double(j['habituel']),
          rythme: j['rythme'] == null ? 1 : _double(j['rythme']),
          vendusAujourdhui: _int(j['vendus_aujourdhui']),
          habituelACetteHeure: _double(j['habituel_a_cette_heure']),
          joursCompares: _int(j['jours_compares']),
          memesJoursCompares: _int(j['memes_jours_compares']),
        );

  @override
  List<Object?> get props => [attendus, habituel, rythme, vendusAujourdhui, habituelACetteHeure, joursCompares];
}

/// Une préparation (« Shawarma ») vue par l'écran cuisine.
class EtatPreparation extends Equatable {
  const EtatPreparation({
    required this.id,
    required this.nom,
    this.actif = true,
    this.produits = const [],
    this.conservationMin = 90,
    this.horizonMin = 45,
    this.lot,
    this.restants = 0,
    this.aRetirer = 0,
    this.propositionQuantite,
    this.cible,
    this.raison = RaisonMiseEnPlace.enCours,
    this.prevision = const PrevisionMiseEnPlace(),
    this.lotsDuJour = 0,
    this.preparesDuJour = 0,
    this.retiresDuJour = 0,
    this.servisDavanceDuJour = 0,
    this.attenteMin,
    this.rappelMin = 10,
    this.enRetard = false,
  });

  final String id;
  final String nom;
  final bool actif;
  final List<String> produits;
  final int conservationMin;
  final int horizonMin;
  final LotMiseEnPlace? lot;
  final int restants;
  final int aRetirer;
  final int? propositionQuantite;
  final int? cible;
  final RaisonMiseEnPlace raison;
  final PrevisionMiseEnPlace prevision;
  final int lotsDuJour;
  final int preparesDuJour;
  final int retiresDuJour;

  /// Shawarmas servis depuis la mise en place aujourd'hui (préparés - jetés - encore prêts).
  final int servisDavanceDuJour;

  /// Minutes depuis que le lot proposé attend d'être lancé (null si rien n'attend).
  final int? attenteMin;

  /// Après combien de minutes le gérant et l'admin sont rappelés.
  final int rappelMin;

  /// Lot proposé et pas lancé depuis au moins [rappelMin] minutes.
  final bool enRetard;

  bool get aLancer => raison == RaisonMiseEnPlace.aLancer && (propositionQuantite ?? 0) > 0;
  bool get doitRetirer => aRetirer > 0;

  /// Écran plein à afficher en cuisine.
  bool get demandeAction => aLancer || doitRetirer;

  /// « Démarrez 4 shawarmas » / « 2 shawarmas à retirer ».
  String get titreAction => doitRetirer
      ? '${quantiteDe(nom, aRetirer)} à retirer'
      : 'Démarrez ${quantiteDe(nom, propositionQuantite ?? 0)}';

  /// Clé stable tant que la même demande reste affichée (rappels, veille).
  String get cleAction => '$id-${lot?.id ?? 'aucun'}-${raison.code}-${propositionQuantite ?? aRetirer}';

  factory EtatPreparation.depuisJson(Map<String, dynamic> j) {
    final prop = j['proposition'] as Map?;
    final auj = j['aujourdhui'] as Map?;
    return EtatPreparation(
      id: j['id'] as String,
      nom: (j['nom'] as String?) ?? 'Shawarma',
      actif: (j['actif'] as bool?) ?? true,
      produits: [for (final p in (j['produits'] as List?) ?? const []) p as String],
      conservationMin: _intOuNull(j['conservation_min']) ?? 90,
      horizonMin: _intOuNull(j['horizon_min']) ?? 45,
      lot: j['lot'] == null ? null : LotMiseEnPlace.depuisJson(Map<String, dynamic>.from(j['lot'] as Map)),
      restants: _int(j['restants']),
      aRetirer: _int(j['a_retirer']),
      propositionQuantite: _intOuNull(prop?['quantite']),
      cible: _intOuNull(prop?['cible']),
      raison: RaisonMiseEnPlace.depuis(j['raison'] as String?),
      prevision: PrevisionMiseEnPlace.depuisJson(
          j['prevision'] == null ? null : Map<String, dynamic>.from(j['prevision'] as Map)),
      lotsDuJour: _int(auj?['lots']),
      preparesDuJour: _int(auj?['prepares']),
      retiresDuJour: _int(auj?['retires']),
      servisDavanceDuJour: _int(auj?['servis_davance']),
      attenteMin: _intOuNull(j['attente_min']),
      rappelMin: _intOuNull(j['rappel_min']) ?? 10,
      enRetard: (j['en_retard'] as bool?) ?? false,
    );
  }

  /// « Ce soir : 3 lots, 11 servis d'avance sur 16 vendus, 1 jeté ».
  String get texteBilan {
    final parts = [
      '$lotsDuJour lot${lotsDuJour > 1 ? 's' : ''}',
      '$servisDavanceDuJour servi${servisDavanceDuJour > 1 ? 's' : ''} d’avance sur ${prevision.vendusAujourdhui} vendu${prevision.vendusAujourdhui > 1 ? 's' : ''}',
      '$retiresDuJour jeté${retiresDuJour > 1 ? 's' : ''}',
    ];
    return 'Aujourd’hui : ${parts.join(', ')}';
  }

  @override
  List<Object?> get props =>
      [id, nom, actif, lot, restants, aRetirer, propositionQuantite, raison, prevision, attenteMin, enRetard, servisDavanceDuJour];
}

/// Réponse de mep_etat.
class EtatMiseEnPlace extends Equatable {
  const EtatMiseEnPlace({this.restaurantId, this.preparations = const []});

  final String? restaurantId;
  final List<EtatPreparation> preparations;

  /// Préparations qui demandent une action (retrait d'abord, puis lancement).
  List<EtatPreparation> get aTraiter => [
        ...preparations.where((p) => p.doitRetirer),
        ...preparations.where((p) => !p.doitRetirer && p.aLancer),
      ];

  bool get demandeAction => aTraiter.isNotEmpty;

  factory EtatMiseEnPlace.depuisJson(Map<String, dynamic> j) => EtatMiseEnPlace(
        restaurantId: j['restaurant_id'] as String?,
        preparations: [
          for (final p in (j['preparations'] as List?) ?? const [])
            EtatPreparation.depuisJson(Map<String, dynamic>.from(p as Map)),
        ],
      );

  @override
  List<Object?> get props => [restaurantId, preparations];
}

// ─────────────────────────────────────────────────────────────────────────────
// Réglages (gérant / admin)
// ─────────────────────────────────────────────────────────────────────────────

class ProduitMiseEnPlace extends Equatable {
  const ProduitMiseEnPlace({required this.produitId, required this.nom, this.portions = 1});

  final String produitId;
  final String nom;
  final double portions;

  Map<String, Object> versJson() => {'produit_id': produitId, 'portions': portions};

  ProduitMiseEnPlace avecPortions(double p) => ProduitMiseEnPlace(produitId: produitId, nom: nom, portions: p);

  @override
  List<Object?> get props => [produitId, nom, portions];
}

class ProduitDisponible extends Equatable {
  const ProduitDisponible({required this.id, required this.nom, this.activite = '', this.poste});

  final String id;
  final String nom;
  final String activite;
  final String? poste;

  @override
  List<Object?> get props => [id, nom, activite, poste];
}

class LotDuJour extends Equatable {
  const LotDuJour({this.lanceLe, this.quantite = 0, this.report = 0, this.retires = 0, this.propose, this.lancePar});

  final DateTime? lanceLe;
  final int quantite;
  final int report;
  final int retires;
  final int? propose;
  final String? lancePar;

  @override
  List<Object?> get props => [lanceLe, quantite, report, retires, propose, lancePar];
}

class PreparationConfig extends Equatable {
  const PreparationConfig({
    this.id,
    this.nom = 'Shawarma',
    this.actif = true,
    this.horizonMin = 45,
    this.conservationMin = 90,
    this.partPct = 80,
    this.lotMin = 2,
    this.lotMax = 6,
    this.relance = 1,
    this.seuilCreux = 2,
    this.rappelMin = 10,
    this.heureDebut = '12:00',
    this.derniereProposition = '22:30',
    this.produits = const [],
    this.etat,
    this.lotsDuJour = const [],
  });

  final String? id;
  final String nom;
  final bool actif;
  final int horizonMin;
  final int conservationMin;
  final int partPct;
  final int lotMin;
  final int lotMax;
  final int relance;
  final int seuilCreux;
  final int rappelMin;
  final String heureDebut;
  final String derniereProposition;
  final List<ProduitMiseEnPlace> produits;
  final EtatPreparation? etat;
  final List<LotDuJour> lotsDuJour;

  Map<String, Object> parametresJson() => {
        'horizon_min': horizonMin,
        'conservation_min': conservationMin,
        'part_pct': partPct,
        'lot_min': lotMin,
        'lot_max': lotMax,
        'relance': relance,
        'seuil_creux': seuilCreux,
        'rappel_min': rappelMin,
        'heure_debut': heureDebut,
        'derniere_proposition': derniereProposition,
      };

  PreparationConfig copie({
    String? nom,
    bool? actif,
    int? horizonMin,
    int? conservationMin,
    int? partPct,
    int? lotMin,
    int? lotMax,
    int? relance,
    int? seuilCreux,
    int? rappelMin,
    String? heureDebut,
    String? derniereProposition,
    List<ProduitMiseEnPlace>? produits,
  }) =>
      PreparationConfig(
        id: id,
        nom: nom ?? this.nom,
        actif: actif ?? this.actif,
        horizonMin: horizonMin ?? this.horizonMin,
        conservationMin: conservationMin ?? this.conservationMin,
        partPct: partPct ?? this.partPct,
        lotMin: lotMin ?? this.lotMin,
        lotMax: lotMax ?? this.lotMax,
        relance: relance ?? this.relance,
        seuilCreux: seuilCreux ?? this.seuilCreux,
        rappelMin: rappelMin ?? this.rappelMin,
        heureDebut: heureDebut ?? this.heureDebut,
        derniereProposition: derniereProposition ?? this.derniereProposition,
        produits: produits ?? this.produits,
        etat: etat,
        lotsDuJour: lotsDuJour,
      );

  factory PreparationConfig.depuisJson(Map<String, dynamic> j) => PreparationConfig(
        id: j['id'] as String?,
        nom: (j['nom'] as String?) ?? 'Shawarma',
        actif: (j['actif'] as bool?) ?? true,
        horizonMin: _intOuNull(j['horizon_min']) ?? 45,
        conservationMin: _intOuNull(j['conservation_min']) ?? 90,
        partPct: _intOuNull(j['part_pct']) ?? 80,
        lotMin: _intOuNull(j['lot_min']) ?? 2,
        lotMax: _intOuNull(j['lot_max']) ?? 6,
        relance: _intOuNull(j['relance']) ?? 1,
        seuilCreux: _intOuNull(j['seuil_creux']) ?? 2,
        rappelMin: _intOuNull(j['rappel_min']) ?? 10,
        heureDebut: (j['heure_debut'] as String?) ?? '12:00',
        derniereProposition: (j['derniere_proposition'] as String?) ?? '22:30',
        produits: [
          for (final p in (j['produits'] as List?) ?? const [])
            ProduitMiseEnPlace(
              produitId: (p as Map)['produit_id'] as String,
              nom: (p['nom'] as String?) ?? '',
              portions: _double(p['portions'] ?? 1),
            ),
        ],
        etat: j['etat'] == null ? null : EtatPreparation.depuisJson(Map<String, dynamic>.from(j['etat'] as Map)),
        lotsDuJour: [
          for (final l in (j['lots_du_jour'] as List?) ?? const [])
            LotDuJour(
              lanceLe: _date((l as Map)['lance_le']),
              quantite: _int(l['quantite']),
              report: _int(l['report']),
              retires: _int(l['retires']),
              propose: _intOuNull(l['propose']),
              lancePar: l['lance_par'] as String?,
            ),
        ],
      );

  @override
  List<Object?> get props => [
        id, nom, actif, horizonMin, conservationMin, partPct, lotMin, lotMax, relance, seuilCreux, rappelMin,
        heureDebut, derniereProposition, produits, etat, lotsDuJour,
      ];
}

class ConfigMiseEnPlace extends Equatable {
  const ConfigMiseEnPlace({this.restaurantId, this.preparations = const [], this.produits = const []});

  final String? restaurantId;
  final List<PreparationConfig> preparations;
  final List<ProduitDisponible> produits;

  factory ConfigMiseEnPlace.depuisJson(Map<String, dynamic> j) => ConfigMiseEnPlace(
        restaurantId: j['restaurant_id'] as String?,
        preparations: [
          for (final p in (j['preparations'] as List?) ?? const [])
            PreparationConfig.depuisJson(Map<String, dynamic>.from(p as Map)),
        ],
        produits: [
          for (final p in (j['produits'] as List?) ?? const [])
            ProduitDisponible(
              id: (p as Map)['id'] as String,
              nom: (p['nom'] as String?) ?? '',
              activite: (p['activite'] as String?) ?? '',
              poste: p['poste'] as String?,
            ),
        ],
      );

  @override
  List<Object?> get props => [restaurantId, preparations, produits];
}

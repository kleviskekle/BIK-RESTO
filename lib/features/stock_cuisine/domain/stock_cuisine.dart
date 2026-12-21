import 'package:equatable/equatable.dart';

/// Verdict d'un ingrédient pour la fin du service (migration 090).
enum StatutStock {
  /// Pas encore de relevé aujourd'hui.
  inconnu,

  /// Le reste couvre même la soirée la plus forte des 4 derniers mêmes jours.
  ok,

  /// Couvre une soirée moyenne, pas une grosse soirée.
  juste,

  /// Ne couvre pas une soirée moyenne : il faut en racheter.
  manque;

  static StatutStock depuis(String? s) => switch (s) {
        'ok' => ok,
        'juste' => juste,
        'manque' => manque,
        _ => inconnu,
      };
}

/// Pourquoi l'application cuisine doit faire un relevé maintenant.
enum RaisonControle {
  /// Heure de contrôle passée (19:00, 20:00...) sans relevé depuis.
  heure,

  /// Beaucoup de portions vendues depuis le dernier relevé.
  commandes,

  /// Le reste estimé vient de passer sous le seuil bas.
  bas;

  static RaisonControle? depuis(String? s) => switch (s) {
        'heure' => heure,
        'commandes' => commandes,
        'bas' => bas,
        _ => null,
      };
}

/// Façon de compter un ingrédient.
enum ModeComptage {
  /// La cuisine donne le nombre restant (pains, portions).
  quantite,

  /// La cuisine choisit Très suffisant / Suffisant / Pas assez (viande, mayonnaise, huile...).
  niveau;

  static ModeComptage depuis(String? s) => s == 'niveau' ? niveau : quantite;
}

/// Réponse de la cuisine en mode niveau.
enum NiveauStock {
  tresSuffisant('tres_suffisant', 'Très suffisant'),
  suffisant('suffisant', 'Suffisant'),
  pasAssez('pas_assez', 'Pas assez');

  const NiveauStock(this.code, this.libelle);
  final String code;
  final String libelle;

  static NiveauStock? depuis(String? s) => values.where((n) => n.code == s).firstOrNull;
}

int? _int(Object? v) => v == null ? null : (v as num).round();

/// Un ingrédient surveillé, avec le relevé du jour et la comparaison aux ventes.
class EtatIngredient extends Equatable {
  const EtatIngredient({
    required this.id,
    required this.nom,
    required this.unite,
    this.mode = ModeComptage.quantite,
    this.niveau,
    this.produits = const [],
    this.dernierReleve,
    this.releveLe,
    this.relevePar,
    this.consommeDepuis = 0,
    this.resteEstime,
    this.besoinMoyen = 0,
    this.besoinMax = 0,
    this.joursCompares = 0,
    this.manque,
    this.statut = StatutStock.inconnu,
    this.raison,
  });

  factory EtatIngredient.depuisJson(Map<String, dynamic> j) => EtatIngredient(
        id: j['id'] as String,
        nom: j['nom'] as String? ?? '',
        unite: j['unite'] as String? ?? 'portions',
        mode: ModeComptage.depuis(j['mode'] as String?),
        niveau: NiveauStock.depuis(j['niveau'] as String?),
        produits: [for (final p in (j['produits'] as List? ?? const [])) '$p'],
        dernierReleve: _int(j['dernier_releve']),
        releveLe: j['releve_le'] == null ? null : DateTime.tryParse(j['releve_le'] as String)?.toLocal(),
        relevePar: j['releve_par'] as String?,
        consommeDepuis: _int(j['consomme_depuis']) ?? 0,
        resteEstime: _int(j['reste_estime']),
        besoinMoyen: _int(j['besoin_moyen']) ?? 0,
        besoinMax: _int(j['besoin_max']) ?? 0,
        joursCompares: _int(j['jours_compares']) ?? 0,
        manque: _int(j['manque']),
        statut: StatutStock.depuis(j['statut'] as String?),
        raison: RaisonControle.depuis(j['raison'] as String?),
      );

  final String id;
  final String nom;

  /// Ce que la cuisine compte : « pains », « portions »...
  final String unite;

  final ModeComptage mode;

  /// Dernière réponse du jour en mode niveau.
  final NiveauStock? niveau;

  bool get parNiveau => mode == ModeComptage.niveau;

  /// Plats qui utilisent cet ingrédient.
  final List<String> produits;

  final int? dernierReleve;
  final DateTime? releveLe;
  final String? relevePar;

  /// Portions vendues depuis le dernier relevé.
  final int consommeDepuis;

  /// Dernier relevé moins ce qui a été vendu depuis (null sans relevé).
  final int? resteEstime;

  /// Vendu habituellement d'ici la fin du service (moyenne / soirée la plus forte).
  final int besoinMoyen;
  final int besoinMax;
  final int joursCompares;

  /// Ce qu'il manque pour une soirée moyenne (null sans relevé).
  final int? manque;
  final StatutStock statut;

  /// Non null : relevé à faire maintenant.
  final RaisonControle? raison;

  bool get aControler => raison != null;

  /// « Il faut environ 8 pains d'ici la fin (jusqu'à 11 les grosses soirées) ».
  String get texteBesoin {
    if (parNiveau) return '';
    if (joursCompares == 0) return 'Pas encore assez de ventes pour comparer';
    if (besoinMax == 0) return 'Habituellement rien d’ici la fin du service';
    final base = 'Il faut environ $besoinMoyen $unite d’ici la fin';
    return besoinMax > besoinMoyen ? '$base (jusqu’à $besoinMax les grosses soirées)' : base;
  }

  /// Phrase du verdict, affichée en cuisine et chez le gérant.
  String get texteVerdict => parNiveau
      ? switch (niveau) {
          null => 'Pas encore vérifié aujourd’hui',
          NiveauStock.pasAssez => 'Pas assez : le gérant et l’admin sont prévenus',
          final n => n.libelle,
        }
      : switch (statut) {
        StatutStock.inconnu => 'Pas encore compté aujourd’hui',
        StatutStock.ok => 'Ça tient toute la soirée',
        StatutStock.juste => 'Juste : ça peut manquer si la soirée est forte',
        StatutStock.manque => 'Ça ne tiendra pas : il manque environ ${manque ?? 0} $unite',
      };

  /// Titre court : « Pain shawarma : reste environ 6 pains », « Viande : Suffisant ».
  String get titre {
    if (parNiveau) return niveau == null ? '$nom : pas vérifié' : '$nom : ${niveau!.libelle}';
    return resteEstime == null ? '$nom : pas compté' : '$nom : reste environ $resteEstime $unite';
  }

  /// Puce du bandeau cuisine.
  String get court => parNiveau
      ? (niveau == null ? nom : '$nom : ${niveau!.libelle}')
      : (resteEstime == null ? nom : '$nom : $resteEstime');

  @override
  List<Object?> get props =>
      [id, statut, resteEstime, raison, dernierReleve, releveLe, besoinMoyen, besoinMax, mode, niveau];
}

/// État des stocks cuisine à l'instant (fonction stock_cuisine_etat).
class EtatStockCuisine extends Equatable {
  const EtatStockCuisine({
    required this.ingredients,
    this.creneau,
    this.prochainCreneau,
    this.finService,
    this.aControler = false,
  });

  factory EtatStockCuisine.depuisJson(Map<String, dynamic> j) => EtatStockCuisine(
        ingredients: [
          for (final e in (j['ingredients'] as List? ?? const []))
            EtatIngredient.depuisJson(Map<String, dynamic>.from(e as Map)),
        ],
        creneau: j['creneau'] as String?,
        prochainCreneau: j['prochain_creneau'] as String?,
        finService: j['fin_service'] as String?,
        aControler: j['a_controler'] as bool? ?? false,
      );

  final List<EtatIngredient> ingredients;

  /// Dernière heure de contrôle passée (« 20:00 »), null avant la première.
  final String? creneau;
  final String? prochainCreneau;
  final String? finService;
  final bool aControler;

  List<EtatIngredient> get aRelever => ingredients.where((i) => i.aControler).toList();

  List<EtatIngredient> get enAlerte =>
      ingredients.where((i) => i.statut == StatutStock.manque || i.statut == StatutStock.juste).toList();

  /// Identifiant du rappel en cours : une nouvelle alerte = un nouvel id.
  String get cleRappel => [
        for (final i in aRelever) '${i.id}:${i.raison?.name}:${i.releveLe?.millisecondsSinceEpoch}',
      ].join('|');

  /// Titre de la sonnerie (cuisine).
  String get titreRappel {
    final raisons = aRelever.map((i) => i.raison).toSet();
    if (raisons.contains(RaisonControle.heure) && creneau != null) return 'Contrôle des stocks de $creneau';
    if (raisons.contains(RaisonControle.bas)) return 'Un ingrédient est presque fini';
    return 'Beaucoup de commandes : recomptez';
  }

  @override
  List<Object?> get props => [ingredients, creneau, prochainCreneau, finService, aControler];
}

/// Plat lié à un ingrédient, avec la quantité utilisée par plat.
class ProduitIngredient extends Equatable {
  const ProduitIngredient({required this.produitId, required this.nom, this.portions = 1});

  factory ProduitIngredient.depuisJson(Map<String, dynamic> j) => ProduitIngredient(
        produitId: j['produit_id'] as String,
        nom: j['nom'] as String? ?? '',
        portions: (j['portions'] as num?)?.toDouble() ?? 1,
      );

  final String produitId;
  final String nom;
  final double portions;

  Map<String, dynamic> versJson() => {'produit_id': produitId, 'portions': portions};

  ProduitIngredient avecPortions(double p) => ProduitIngredient(produitId: produitId, nom: nom, portions: p);

  @override
  List<Object?> get props => [produitId, portions];
}

class IngredientConfig extends Equatable {
  const IngredientConfig({
    this.id,
    required this.nom,
    this.unite = 'portions',
    this.mode = ModeComptage.quantite,
    this.actif = true,
    this.produits = const [],
  });

  factory IngredientConfig.depuisJson(Map<String, dynamic> j) => IngredientConfig(
        id: j['id'] as String?,
        nom: j['nom'] as String? ?? '',
        unite: j['unite'] as String? ?? 'portions',
        mode: ModeComptage.depuis(j['mode'] as String?),
        actif: j['actif'] as bool? ?? true,
        produits: [
          for (final p in (j['produits'] as List? ?? const []))
            ProduitIngredient.depuisJson(Map<String, dynamic>.from(p as Map)),
        ],
      );

  /// null : pas encore enregistré.
  final String? id;
  final String nom;
  final String unite;
  final ModeComptage mode;
  final bool actif;
  final List<ProduitIngredient> produits;

  @override
  List<Object?> get props => [id, nom, unite, mode, actif, produits];
}

class ProduitCuisine extends Equatable {
  const ProduitCuisine({required this.id, required this.nom, this.activite = '', this.poste = ''});

  factory ProduitCuisine.depuisJson(Map<String, dynamic> j) => ProduitCuisine(
        id: j['id'] as String,
        nom: j['nom'] as String? ?? '',
        activite: j['activite'] as String? ?? '',
        poste: j['poste'] as String? ?? '',
      );

  final String id;
  final String nom;
  final String activite;
  final String poste;

  @override
  List<Object?> get props => [id];
}

class ParametresStock extends Equatable {
  const ParametresStock({
    this.heures = defautHeures,
    this.rappelApresPortions = 15,
    this.seuilBas = 5,
    this.finService = '23:59',
  });

  static const defautHeures = ['19:00', '20:00', '21:00', '22:00', '22:30'];

  factory ParametresStock.depuisJson(Map<String, dynamic> j) => ParametresStock(
        heures: [for (final h in (j['heures_controle'] as List? ?? defautHeures)) '$h'],
        rappelApresPortions: _int(j['rappel_apres_portions']) ?? 15,
        seuilBas: _int(j['seuil_bas']) ?? 5,
        finService: j['fin_service'] as String? ?? '23:59',
      );

  final List<String> heures;
  final int rappelApresPortions;
  final int seuilBas;
  final String finService;

  ParametresStock copyWith({List<String>? heures, int? rappelApresPortions, int? seuilBas, String? finService}) =>
      ParametresStock(
        heures: heures ?? this.heures,
        rappelApresPortions: rappelApresPortions ?? this.rappelApresPortions,
        seuilBas: seuilBas ?? this.seuilBas,
        finService: finService ?? this.finService,
      );

  @override
  List<Object?> get props => [heures, rappelApresPortions, seuilBas, finService];
}

class ConfigStockCuisine extends Equatable {
  const ConfigStockCuisine({
    required this.ingredients,
    required this.produits,
    this.parametres = const ParametresStock(),
  });

  factory ConfigStockCuisine.depuisJson(Map<String, dynamic> j) => ConfigStockCuisine(
        ingredients: [
          for (final e in (j['ingredients'] as List? ?? const []))
            IngredientConfig.depuisJson(Map<String, dynamic>.from(e as Map)),
        ],
        produits: [
          for (final e in (j['produits'] as List? ?? const []))
            ProduitCuisine.depuisJson(Map<String, dynamic>.from(e as Map)),
        ],
        parametres: ParametresStock.depuisJson(Map<String, dynamic>.from((j['parametres'] as Map?) ?? const {})),
      );

  final List<IngredientConfig> ingredients;
  final List<ProduitCuisine> produits;
  final ParametresStock parametres;

  @override
  List<Object?> get props => [ingredients, produits, parametres];
}

/// "HH:MM" valide (0:00 à 23:59), remis au format « 19:00 ».
String? heureNormalisee(String saisie) {
  final m = RegExp(r'^\s*([01]?\d|2[0-3])\s*[:hH]\s*([0-5]\d)?\s*$').firstMatch(saisie);
  if (m == null) return null;
  return '${m.group(1)!.padLeft(2, '0')}:${m.group(2) ?? '00'}';
}

String _sansAccents(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[àâ]'), 'a')
    .replaceAll(RegExp('[ïî]'), 'i')
    .replaceAll(RegExp('[ôö]'), 'o')
    .replaceAll(RegExp('[ùûü]'), 'u');

bool _contientUn(String nom, List<String> mots) {
  final n = _sansAccents(nom);
  return mots.any(n.contains);
}

const _motsShawarma = ['shawarma', 'chawarma', 'shawa', 'shwarma'];
const _motsBurger = ['burger'];
const _motsFriture = ['frite', 'alloco', 'ail', 'pane', 'saute', 'saucisse', 'kfc', 'pilon', 'cuisse', 'omelette', 'poulet', 'poisson'];

/// Ingrédients proposés au départ (le gérant ajuste ensuite), à partir des
/// noms des plats : pains shawarma et burger comptés en nombre ; viande,
/// mayonnaise, chou et huile en niveau (Très suffisant / Suffisant / Pas assez).
/// N'ajoute que ceux qui ont au moins un plat et qui n'existent pas déjà.
List<IngredientConfig> propositionsDeBase(List<ProduitCuisine> produits, {List<IngredientConfig> existants = const []}) {
  List<ProduitIngredient> plats(bool Function(String nom) garde) => [
        for (final p in produits)
          if (garde(p.nom)) ProduitIngredient(produitId: p.id, nom: p.nom),
      ];
  bool shawarma(String n) => _contientUn(n, _motsShawarma);
  bool burger(String n) => _contientUn(n, _motsBurger);

  final propositions = [
    IngredientConfig(nom: 'Pain shawarma', unite: 'pains', produits: plats(shawarma)),
    IngredientConfig(nom: 'Pain burger', unite: 'pains', produits: plats(burger)),
    IngredientConfig(
      nom: 'Viande',
      mode: ModeComptage.niveau,
      produits: plats((n) => shawarma(n) || burger(n) || _contientUn(n, ['viande'])),
    ),
    IngredientConfig(
      nom: 'Mayonnaise',
      mode: ModeComptage.niveau,
      produits: plats((n) => shawarma(n) || burger(n)),
    ),
    IngredientConfig(
      nom: 'Chou',
      mode: ModeComptage.niveau,
      produits: plats((n) => shawarma(n) || burger(n) || _contientUn(n, ['choux', 'chou'])),
    ),
    IngredientConfig(
      nom: 'Huile',
      mode: ModeComptage.niveau,
      produits: plats((n) => _contientUn(n, _motsFriture)),
    ),
  ];
  final dejaLa = existants.map((e) => _sansAccents(e.nom.trim())).toSet();
  return [
    for (final p in propositions)
      if (p.produits.isNotEmpty && !dejaLa.contains(_sansAccents(p.nom))) p,
  ];
}

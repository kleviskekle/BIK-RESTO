import 'package:equatable/equatable.dart';

/// Où en est un défi pour la serveuse connectée.
enum EtatDefi {
  /// Le créneau n'a pas commencé (cadenas sur le chemin).
  aVenir,

  /// Créneau en cours, objectif pas encore atteint.
  enCours,

  /// Objectif atteint : bonus gagné.
  reussi,

  /// Mode « la première » : une autre serveuse l'a gagné.
  pris,

  /// Créneau terminé sans atteindre l'objectif.
  manque,

  /// Arrêté par le gérant avant d'être gagné.
  arrete,
}

/// Les deux façons de gagner un défi.
enum ModeDefi {
  /// Toute serveuse qui atteint l'objectif gagne le bonus.
  chacune,

  /// Seule la première qui l'atteint gagne.
  premiere;

  static ModeDefi depuis(String? s) => s == 'premiere' ? premiere : chacune;

  String get libelle => switch (this) {
        chacune => 'Chacune peut gagner',
        premiere => 'La première gagne',
      };
}

class ProduitDefi extends Equatable {
  const ProduitDefi({required this.id, required this.nom});

  final String id;
  final String nom;

  factory ProduitDefi.depuisJson(Map<String, dynamic> j) =>
      ProduitDefi(id: j['id'] as String, nom: (j['nom'] as String?) ?? '');

  @override
  List<Object?> get props => [id, nom];
}

/// Un palier : un gain dès [seuil] ventes. Le dernier est l'objectif du défi.
class PalierDefi extends Equatable {
  const PalierDefi({required this.seuil, required this.bonusCfa, this.gagne = false, this.final_ = false});

  final int seuil;
  final int bonusCfa;
  final bool gagne;

  /// Objectif final du défi (et non un palier intermédiaire).
  final bool final_;

  Map<String, Object> versJson() => {'quantite': seuil, 'bonus_cfa': bonusCfa};

  @override
  List<Object?> get props => [seuil, bonusCfa, gagne, final_];
}

/// Une ligne de la course entre serveuses.
class RangDefi extends Equatable {
  const RangDefi({required this.nom, required this.vendus, this.moi = false});

  final String nom;
  final int vendus;
  final bool moi;

  @override
  List<Object?> get props => [nom, vendus, moi];
}

int _entier(Object? v) => switch (v) {
      final num n => n.round(),
      final String s => num.tryParse(s)?.round() ?? 0,
      _ => 0,
    };

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// Un défi tel que la serveuse le voit (RPC mes_defis, migration 092).
class Defi extends Equatable {
  const Defi({
    required this.id,
    required this.libelle,
    required this.quantite,
    required this.debut,
    required this.fin,
    required this.bonusCfa,
    required this.mode,
    required this.produits,
    this.titre = '',
    this.actif = true,
    this.vendus = 0,
    this.gagne = false,
    this.gagneLe,
    this.vu = false,
    this.gagnante,
    this.paliers = const [],
    this.paliersGagnes = const {},
    this.bonusGagneCfa = 0,
    this.aCollecterCfa = 0,
    this.aCollecterSeuil,
    this.classement = const [],
    this.quotidienId,
  });

  final String id;
  final String titre;
  final String libelle;
  final int quantite;
  final DateTime debut;
  final DateTime fin;
  final int bonusCfa;
  final ModeDefi mode;
  final bool actif;
  final List<ProduitDefi> produits;
  final int vendus;
  final bool gagne;
  final DateTime? gagneLe;

  /// Gain déjà « collecté » (animation du coffre vue).
  final bool vu;

  /// Mode « la première » : prénom de celle qui l'a gagné.
  final String? gagnante;

  /// Paliers intermédiaires (sans l'objectif final), triés.
  final List<PalierDefi> paliers;

  /// Seuils déjà gagnés par la serveuse (paliers et objectif).
  final Set<int> paliersGagnes;
  final int bonusGagneCfa;

  /// Gains pas encore collectés (coffre à ouvrir) et plus haut seuil concerné.
  final int aCollecterCfa;
  final int? aCollecterSeuil;

  /// Course : toutes les serveuses, de la première à la dernière.
  final List<RangDefi> classement;

  /// Défi permanent dont ce défi du jour est issu (migration 098), sinon null.
  final String? quotidienId;

  /// Revient chaque jour jusqu'à la pause.
  bool get chaqueJour => quotidienId != null;

  factory Defi.depuisJson(Map<String, dynamic> j) => Defi(
        id: j['id'] as String,
        titre: (j['titre'] as String?) ?? '',
        libelle: (j['libelle'] as String?) ?? '',
        quantite: _entier(j['quantite']),
        debut: _date(j['debut']) ?? DateTime.now(),
        fin: _date(j['fin']) ?? DateTime.now(),
        bonusCfa: _entier(j['bonus_cfa']),
        mode: ModeDefi.depuis(j['mode'] as String?),
        actif: j['actif'] as bool? ?? true,
        produits: [
          for (final p in (j['produits'] as List? ?? const []))
            ProduitDefi.depuisJson(Map<String, dynamic>.from(p as Map)),
        ],
        vendus: _entier(j['vendus']),
        gagne: j['gagne'] as bool? ?? false,
        gagneLe: _date(j['gagne_le']),
        vu: j['vu'] as bool? ?? false,
        gagnante: j['gagnante'] as String?,
        paliers: [
          for (final p in (j['paliers'] as List? ?? const []))
            PalierDefi(seuil: _entier((p as Map)['quantite']), bonusCfa: _entier(p['bonus_cfa'])),
        ],
        paliersGagnes: {for (final x in (j['paliers_gagnes'] as List? ?? const [])) _entier(x)},
        bonusGagneCfa: _entier(j['bonus_gagne_cfa']),
        aCollecterCfa: _entier(j['a_collecter_cfa']),
        aCollecterSeuil: j['a_collecter_seuil'] == null ? null : _entier(j['a_collecter_seuil']),
        classement: [
          for (final r in (j['classement'] as List? ?? const []))
            RangDefi(
              nom: ((r as Map)['nom'] as String?) ?? '',
              vendus: _entier(r['vendus']),
              moi: r['moi'] as bool? ?? false,
            ),
        ],
        quotidienId: j['quotidien_id'] as String?,
      );

  /// Paliers puis objectif final, avec ce qui est gagné.
  List<PalierDefi> get tousPaliers => [
        for (final p in paliers)
          PalierDefi(seuil: p.seuil, bonusCfa: p.bonusCfa, gagne: paliersGagnes.contains(p.seuil)),
        PalierDefi(seuil: quantite, bonusCfa: bonusCfa, gagne: gagne, final_: true),
      ];

  /// Prochain gain à viser (null si tout est gagné, ou objectif pris par une autre).
  PalierDefi? get prochainPalier {
    for (final p in tousPaliers) {
      if (p.gagne) continue;
      if (p.final_ && gagnante != null) return null;
      return p;
    }
    return null;
  }

  /// Ventes qui manquent pour le prochain gain.
  int get restantProchain => ((prochainPalier?.seuil ?? quantite) - vendus).clamp(0, quantite);

  /// Gain total possible (paliers + objectif).
  int get bonusTotalCfa => tousPaliers.fold(0, (t, p) => t + p.bonusCfa);

  /// Rang de la serveuse dans la course (1 = en tête), null sans course.
  int? get monRang {
    if (classement.length < 2) return null;
    final i = classement.indexWhere((r) => r.moi);
    return i < 0 ? null : i + 1;
  }

  /// Ventes qui manquent (0 si atteint).
  int get restant => (quantite - vendus).clamp(0, quantite);

  /// Avancement entre 0 et 1.
  double get progression => quantite == 0 ? 0 : (vendus / quantite).clamp(0, 1).toDouble();

  /// Nom des produits pour une phrase : « SHAWARMA » ou « SHAWARMA, SHAWARMA POULET ».
  String get nomProduits {
    if (titre.trim().isNotEmpty) return titre.trim();
    if (produits.isEmpty) return 'produits';
    if (produits.length <= 2) return produits.map((p) => p.nom).join(' ou ');
    return '${produits.first.nom} (+${produits.length - 1})';
  }

  bool contient(String produitId) => produits.any((p) => p.id == produitId);

  EtatDefi etat(DateTime maintenant) {
    if (gagne) return EtatDefi.reussi;
    if (gagnante != null && prochainPalier == null) return EtatDefi.pris;
    if (!actif) return EtatDefi.arrete;
    if (maintenant.isBefore(debut)) return EtatDefi.aVenir;
    if (!maintenant.isBefore(fin)) return EtatDefi.manque;
    return EtatDefi.enCours;
  }

  Defi copieAvec({bool? vu}) => Defi(
        id: id,
        titre: titre,
        libelle: libelle,
        quantite: quantite,
        debut: debut,
        fin: fin,
        bonusCfa: bonusCfa,
        mode: mode,
        actif: actif,
        produits: produits,
        vendus: vendus,
        gagne: gagne,
        gagneLe: gagneLe,
        vu: vu ?? this.vu,
        gagnante: gagnante,
        paliers: paliers,
        paliersGagnes: paliersGagnes,
        bonusGagneCfa: bonusGagneCfa,
        aCollecterCfa: vu == true ? 0 : aCollecterCfa,
        aCollecterSeuil: vu == true ? null : aCollecterSeuil,
        classement: classement,
        quotidienId: quotidienId,
      );

  @override
  List<Object?> get props =>
      [id, titre, libelle, quantite, debut, fin, bonusCfa, mode, actif, produits, vendus, gagne, gagneLe, vu, gagnante,
       paliers, paliersGagnes, bonusGagneCfa, aCollecterCfa, aCollecterSeuil, classement, quotidienId];
}

/// Les défis du jour de la serveuse connectée.
class MesDefis extends Equatable {
  const MesDefis({
    required this.defis,
    required this.bonusJourCfa,
    required this.eligible,
    this.decalageHorloge = Duration.zero,
  });

  static const vide = MesDefis(defis: [], bonusJourCfa: 0, eligible: false);

  final List<Defi> defis;
  final int bonusJourCfa;

  /// Seules les serveuses gagnent des bonus.
  final bool eligible;

  /// Heure du serveur moins heure de l'appareil (horloge de l'appareil fausse).
  final Duration decalageHorloge;

  factory MesDefis.depuisJson(Map<String, dynamic> j, {DateTime? recuLe}) {
    final serveur = _date(j['maintenant']);
    return MesDefis(
      defis: [
        for (final d in (j['defis'] as List? ?? const [])) Defi.depuisJson(Map<String, dynamic>.from(d as Map)),
      ],
      bonusJourCfa: _entier(j['bonus_jour_cfa']),
      eligible: j['eligible'] as bool? ?? false,
      decalageHorloge: serveur == null ? Duration.zero : serveur.difference(recuLe ?? DateTime.now()),
    );
  }

  DateTime maintenant([DateTime? appareil]) => (appareil ?? DateTime.now()).add(decalageHorloge);

  /// Défis visibles sur le chemin (les arrêtés non gagnés sont retirés).
  List<Defi> get chemin => [for (final d in defis) if (d.actif || d.gagne) d];

  /// Défi à mettre en avant : le premier en cours (le plus proche de la fin),
  /// sinon le prochain à venir.
  Defi? enAvant(DateTime maintenant) {
    final enCours = [for (final d in chemin) if (d.etat(maintenant) == EtatDefi.enCours) d]
      ..sort((a, b) => a.fin.compareTo(b.fin));
    if (enCours.isNotEmpty) return enCours.first;
    final aVenir = [for (final d in chemin) if (d.etat(maintenant) == EtatDefi.aVenir) d]
      ..sort((a, b) => a.debut.compareTo(b.debut));
    return aVenir.firstOrNull;
  }

  /// Bonus encore possible aujourd'hui (défis en cours et à venir).
  int bonusEnJeu(DateTime maintenant) => chemin
      .where((d) => const {EtatDefi.enCours, EtatDefi.aVenir}.contains(d.etat(maintenant)))
      .fold(0, (t, d) => t + d.tousPaliers.where((p) => !p.gagne).fold(0, (s, p) => s + p.bonusCfa));

  /// Vaut la peine d'ouvrir la page des défis : un défi en cours ou à venir,
  /// ou un gain pas encore collecté.
  bool aMontrer(DateTime maintenant) =>
      eligible &&
      (aCollecter.isNotEmpty ||
          chemin.any((d) => const {EtatDefi.enCours, EtatDefi.aVenir}.contains(d.etat(maintenant))));

  /// Gains pas encore « collectés » (palier ou objectif).
  List<Defi> get aCollecter => [for (final d in defis) if (d.aCollecterCfa > 0) d];

  /// Défi en cours (non gagné) par produit : pastille sur les tuiles.
  Map<String, Defi> produitsEnDefi(DateTime maintenant) {
    final r = <String, Defi>{};
    for (final d in chemin) {
      if (d.etat(maintenant) != EtatDefi.enCours) continue;
      for (final p in d.produits) {
        final deja = r[p.id];
        if (deja == null || d.bonusCfa > deja.bonusCfa) r[p.id] = d;
      }
    }
    return r;
  }

  MesDefis copieAvec({List<Defi>? defis}) => MesDefis(
        defis: defis ?? this.defis,
        bonusJourCfa: bonusJourCfa,
        eligible: eligible,
        decalageHorloge: decalageHorloge,
      );

  @override
  List<Object?> get props => [defis, bonusJourCfa, eligible];
}

// ─────────────────────────────────────────────────────────────────────────────
// Gérant / admin (RPC defis_equipe)
// ─────────────────────────────────────────────────────────────────────────────

class SuiviServeuse extends Equatable {
  const SuiviServeuse({required this.id, required this.nom, required this.vendus, required this.gagne, this.bonusCfa = 0});

  final String id;
  final String nom;
  final int vendus;

  /// Objectif final atteint.
  final bool gagne;

  /// Bonus gagnés sur ce défi (paliers compris).
  final int bonusCfa;

  factory SuiviServeuse.depuisJson(Map<String, dynamic> j) => SuiviServeuse(
        id: j['id'] as String,
        nom: (j['nom'] as String?) ?? '',
        vendus: _entier(j['vendus']),
        gagne: j['gagne'] as bool? ?? false,
        bonusCfa: _entier(j['bonus_cfa']),
      );

  @override
  List<Object?> get props => [id, nom, vendus, gagne, bonusCfa];
}

class DefiEquipe extends Equatable {
  const DefiEquipe({required this.defi, required this.utilisateurId, required this.serveuses, required this.bonusVersesCfa});

  final Defi defi;

  /// null = toutes les serveuses.
  final String? utilisateurId;
  final List<SuiviServeuse> serveuses;
  final int bonusVersesCfa;

  factory DefiEquipe.depuisJson(Map<String, dynamic> j) => DefiEquipe(
        defi: Defi.depuisJson(j),
        utilisateurId: j['utilisateur_id'] as String?,
        serveuses: [
          for (final s in (j['serveuses'] as List? ?? const []))
            SuiviServeuse.depuisJson(Map<String, dynamic>.from(s as Map)),
        ],
        bonusVersesCfa: _entier(j['bonus_verses_cfa']),
      );

  @override
  List<Object?> get props => [defi, utilisateurId, serveuses, bonusVersesCfa];
}

class ProduitCatalogueDefi extends Equatable {
  const ProduitCatalogueDefi({required this.id, required this.nom, required this.prix, required this.activite});

  final String id;
  final String nom;
  final int prix;
  final String activite;

  factory ProduitCatalogueDefi.depuisJson(Map<String, dynamic> j) => ProduitCatalogueDefi(
        id: j['id'] as String,
        nom: (j['nom'] as String?) ?? '',
        prix: _entier(j['prix']),
        activite: (j['activite'] as String?) ?? '',
      );

  @override
  List<Object?> get props => [id, nom, prix, activite];
}

class ServeuseDefi extends Equatable {
  const ServeuseDefi({required this.id, required this.nom});

  final String id;
  final String nom;

  @override
  List<Object?> get props => [id, nom];
}

class DefisEquipeJour extends Equatable {
  const DefisEquipeJour({
    required this.restaurantId,
    required this.jour,
    required this.defis,
    required this.serveuses,
    required this.produits,
    this.quotidiens = const [],
    this.decalageHorloge = Duration.zero,
  });

  final String restaurantId;
  final DateTime jour;
  final List<DefiEquipe> defis;

  /// Défis permanents (actifs puis en pause).
  final List<DefiQuotidien> quotidiens;
  final List<ServeuseDefi> serveuses;
  final List<ProduitCatalogueDefi> produits;
  final Duration decalageHorloge;

  factory DefisEquipeJour.depuisJson(Map<String, dynamic> j, {DateTime? recuLe}) {
    final serveur = _date(j['maintenant']);
    return DefisEquipeJour(
      restaurantId: (j['restaurant_id'] as String?) ?? '',
      jour: DateTime.tryParse((j['jour'] as String?) ?? '') ?? DateTime.now(),
      defis: [
        for (final d in (j['defis'] as List? ?? const [])) DefiEquipe.depuisJson(Map<String, dynamic>.from(d as Map)),
      ],
      serveuses: [
        for (final s in (j['serveuses'] as List? ?? const []))
          ServeuseDefi(id: (s as Map)['id'] as String, nom: (s['nom'] as String?) ?? ''),
      ],
      produits: [
        for (final p in (j['produits'] as List? ?? const []))
          ProduitCatalogueDefi.depuisJson(Map<String, dynamic>.from(p as Map)),
      ],
      quotidiens: [
        for (final q in (j['quotidiens'] as List? ?? const []))
          DefiQuotidien.depuisJson(Map<String, dynamic>.from(q as Map)),
      ],
      decalageHorloge: serveur == null ? Duration.zero : serveur.difference(recuLe ?? DateTime.now()),
    );
  }

  DateTime maintenant([DateTime? appareil]) => (appareil ?? DateTime.now()).add(decalageHorloge);

  @override
  List<Object?> get props => [restaurantId, jour, defis, serveuses, produits, quotidiens];
}

/// Défi permanent : se répète chaque jour jusqu'à la pause (migration 098).
class DefiQuotidien extends Equatable {
  const DefiQuotidien({
    required this.id,
    required this.quantite,
    required this.heureDebut,
    required this.heureFin,
    required this.bonusCfa,
    required this.produits,
    this.titre = '',
    this.mode = ModeDefi.chacune,
    this.paliers = const [],
    this.utilisateurId,
    this.serveuse,
    this.enPause = false,
    this.bonusVersesCfa = 0,
  });

  final String id;
  final String titre;
  final int quantite;

  /// « HH:MM », heure de Lomé.
  final String heureDebut;
  final String heureFin;
  final int bonusCfa;
  final ModeDefi mode;
  final List<PalierDefi> paliers;
  final List<ProduitDefi> produits;

  /// null = toutes les serveuses.
  final String? utilisateurId;
  final String? serveuse;
  final bool enPause;

  /// Bonus gagnés depuis la création, tous jours confondus.
  final int bonusVersesCfa;

  String get nomProduits {
    if (titre.trim().isNotEmpty) return titre.trim();
    if (produits.isEmpty) return 'produits';
    if (produits.length <= 2) return produits.map((p) => p.nom).join(' ou ');
    return '${produits.first.nom} (+${produits.length - 1})';
  }

  bool get traverseMinuit => heureFin.compareTo(heureDebut) <= 0;

  factory DefiQuotidien.depuisJson(Map<String, dynamic> j) => DefiQuotidien(
        id: j['id'] as String,
        titre: (j['titre'] as String?) ?? '',
        quantite: _entier(j['quantite']),
        heureDebut: (j['heure_debut'] as String?) ?? '00:00',
        heureFin: (j['heure_fin'] as String?) ?? '00:00',
        bonusCfa: _entier(j['bonus_cfa']),
        mode: ModeDefi.depuis(j['mode'] as String?),
        paliers: [
          for (final p in (j['paliers'] as List? ?? const []))
            PalierDefi(seuil: _entier((p as Map)['quantite']), bonusCfa: _entier(p['bonus_cfa'])),
        ],
        produits: [
          for (final p in (j['produits'] as List? ?? const []))
            ProduitDefi.depuisJson(Map<String, dynamic>.from(p as Map)),
        ],
        utilisateurId: j['utilisateur_id'] as String?,
        serveuse: j['serveuse'] as String?,
        enPause: j['en_pause'] as bool? ?? false,
        bonusVersesCfa: _entier(j['bonus_verses_cfa']),
      );

  /// Sert de modèle au formulaire (« Refaire »), au créneau de [jour].
  DefiEquipe commeModele(DateTime jour) {
    DateTime a(String hhmm) {
      final [h, m] = hhmm.split(':').map(int.parse).toList();
      return DateTime(jour.year, jour.month, jour.day, h, m);
    }

    final debut = a(heureDebut);
    var fin = a(heureFin);
    if (!fin.isAfter(debut)) fin = fin.add(const Duration(days: 1));
    return DefiEquipe(
      defi: Defi(
        id: id,
        titre: titre,
        libelle: '',
        quantite: quantite,
        debut: debut,
        fin: fin,
        bonusCfa: bonusCfa,
        mode: mode,
        produits: produits,
        paliers: paliers,
        quotidienId: id,
      ),
      utilisateurId: utilisateurId,
      serveuses: const [],
      bonusVersesCfa: 0,
    );
  }

  @override
  List<Object?> get props =>
      [id, titre, quantite, heureDebut, heureFin, bonusCfa, mode, paliers, produits, utilisateurId, serveuse, enPause, bonusVersesCfa];
}

/// Ce que le gérant saisit pour un nouveau défi.
class NouveauDefi {
  const NouveauDefi({
    required this.produitIds,
    required this.quantite,
    required this.jour,
    required this.heureDebut,
    required this.heureFin,
    required this.bonusCfa,
    this.mode = ModeDefi.chacune,
    this.utilisateurId,
    this.titre = '',
    this.paliers = const [],
    this.chaqueJour = false,
  });

  final List<String> produitIds;
  final int quantite;
  final DateTime jour;

  /// « HH:MM », heure de Lomé.
  final String heureDebut;
  final String heureFin;
  final int bonusCfa;
  final ModeDefi mode;
  final String? utilisateurId;
  final String titre;

  /// Paliers intermédiaires (seuil < quantité), 3 au plus.
  final List<PalierDefi> paliers;

  /// Défi permanent : revient chaque jour jusqu'à la pause.
  final bool chaqueJour;
}

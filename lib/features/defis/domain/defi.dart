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

int _entier(Object? v) => switch (v) {
      final num n => n.round(),
      final String s => num.tryParse(s)?.round() ?? 0,
      _ => 0,
    };

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// Un défi tel que la serveuse le voit (RPC mes_defis, migration 091).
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
      );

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
    if (gagnante != null) return EtatDefi.pris;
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
      );

  @override
  List<Object?> get props =>
      [id, titre, libelle, quantite, debut, fin, bonusCfa, mode, actif, produits, vendus, gagne, gagneLe, vu, gagnante];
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
      .fold(0, (t, d) => t + d.bonusCfa);

  /// Gains pas encore « collectés ».
  List<Defi> get aCollecter => [for (final d in defis) if (d.gagne && !d.vu) d];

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
  const SuiviServeuse({required this.id, required this.nom, required this.vendus, required this.gagne});

  final String id;
  final String nom;
  final int vendus;
  final bool gagne;

  factory SuiviServeuse.depuisJson(Map<String, dynamic> j) => SuiviServeuse(
        id: j['id'] as String,
        nom: (j['nom'] as String?) ?? '',
        vendus: _entier(j['vendus']),
        gagne: j['gagne'] as bool? ?? false,
      );

  @override
  List<Object?> get props => [id, nom, vendus, gagne];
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
    this.decalageHorloge = Duration.zero,
  });

  final String restaurantId;
  final DateTime jour;
  final List<DefiEquipe> defis;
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
      decalageHorloge: serveur == null ? Duration.zero : serveur.difference(recuLe ?? DateTime.now()),
    );
  }

  DateTime maintenant([DateTime? appareil]) => (appareil ?? DateTime.now()).add(decalageHorloge);

  @override
  List<Object?> get props => [restaurantId, jour, defis, serveuses, produits];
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
}

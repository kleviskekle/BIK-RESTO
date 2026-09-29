import 'package:equatable/equatable.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

/// Valeurs de `lignes_commande.statut_cuisine`.
enum StatutCuisine {
  enAttente('en_attente', 'À préparer'),
  enPreparation('en_preparation', 'En préparation'),
  prete('prete', 'Prêtes');

  const StatutCuisine(this.code, this.libelle);

  final String code;
  final String libelle;

  static StatutCuisine depuisCode(String? code) =>
      values.firstWhere((s) => s.code == code, orElse: () => StatutCuisine.enAttente);
}

/// Poste de préparation (colonne `me_activites.poste_preparation`).
enum PosteCuisine {
  cuisine('cuisine', 'Cuisine'),
  bar('bar', 'Bar'),
  glacier('glacier', 'Glacier'),
  grill('grill', 'Brochettes');

  const PosteCuisine(this.code, this.libelle);

  final String code;
  final String libelle;

  static PosteCuisine? depuisCode(String? code) {
    for (final p in values) {
      if (p.code == code) return p;
    }
    return null;
  }
}

/// Quantité de pièces d'un article encore à cuire (synthèse du grill).
class PiecesACuire extends Equatable {
  const PiecesACuire(this.produit, this.quantite, {this.enCuisson = 0});

  final String produit;

  /// Total à cuire (en attente + en cuisson).
  final int quantite;

  /// Dont déjà sur le feu.
  final int enCuisson;

  /// Regroupe par article les lignes non prêtes, de la plus grosse quantité
  /// à la plus petite.
  static List<PiecesACuire> depuis(List<CommandeCuisine> commandes) {
    final total = <String, int>{};
    final cuisson = <String, int>{};
    for (final c in commandes) {
      for (final l in c.lignes) {
        if (l.statut == StatutCuisine.prete) continue;
        total[l.produit] = (total[l.produit] ?? 0) + l.quantite;
        if (l.statut == StatutCuisine.enPreparation) {
          cuisson[l.produit] = (cuisson[l.produit] ?? 0) + l.quantite;
        }
      }
    }
    final liste = [
      for (final e in total.entries) PiecesACuire(e.key, e.value, enCuisson: cuisson[e.key] ?? 0),
    ]..sort((a, b) =>
        b.quantite != a.quantite ? b.quantite.compareTo(a.quantite) : a.produit.compareTo(b.produit));
    return liste;
  }

  @override
  List<Object?> get props => [produit, quantite, enCuisson];
}

/// Ce qu'affiche l'écran de préparation.
class TableauCuisine extends Equatable {
  const TableauCuisine({required this.posteImpose, required this.commandes});

  /// Poste du cuisinier connecté : le serveur ne renvoie que ses articles.
  /// null pour un manager / admin (tous les postes).
  final PosteCuisine? posteImpose;
  final List<CommandeCuisine> commandes;

  TableauCuisine avecCommandes(List<CommandeCuisine> commandes) =>
      TableauCuisine(posteImpose: posteImpose, commandes: commandes);

  /// File de l'accusé de réception : commandes reçues au poste, pas encore
  /// acceptées, la plus ancienne d'abord. Vide en supervision (manager / admin).
  List<CommandeCuisine> get aAccepter => posteImpose == null
      ? const []
      : (commandes
          .where((c) => c.lignesDuPoste(null).isNotEmpty && c.etapePour(null) == StatutCuisine.enAttente)
          .toList()
        ..sort((a, b) => a.creeLe.compareTo(b.creeLe)));

  @override
  List<Object?> get props => [posteImpose, commandes];
}

class LigneCuisine extends Equatable {
  const LigneCuisine({
    required this.id,
    required this.produit,
    required this.activiteId,
    required this.activite,
    required this.quantite,
    required this.statut,
    this.prixUnitaire,
  });

  final String id;
  final String produit;
  final String activiteId;
  final String activite;
  final int quantite;
  final StatutCuisine statut;

  /// Prix unitaire en FCFA (affiché au manager, en lecture seule).
  final int? prixUnitaire;

  int? get montant => prixUnitaire == null ? null : prixUnitaire! * quantite;

  LigneCuisine avecStatut(StatutCuisine s) => LigneCuisine(
        id: id,
        produit: produit,
        activiteId: activiteId,
        activite: activite,
        quantite: quantite,
        statut: s,
        prixUnitaire: prixUnitaire,
      );

  @override
  List<Object?> get props => [id, produit, activiteId, activite, quantite, statut, prixUnitaire];
}

class CommandeCuisine extends Equatable {
  const CommandeCuisine({
    required this.id,
    required this.numero,
    required this.type,
    required this.numTable,
    required this.statut,
    required this.creeLe,
    required this.serveuse,
    required this.lignes,
    this.termineLe,
    this.emetteurRole,
    this.total,
  });

  /// Montant total de la commande en FCFA (affiché au manager).
  final int? total;

  /// Rôle de l'émetteur (utilisateurs.role : serveuse, manager...).
  final String? emetteurRole;

  /// « Awa Serveuse (Serveuse) » : affiché sur l'accusé de réception.
  String get emetteur {
    final role = switch (emetteurRole) {
      'serveuse' => 'Serveuse',
      'manager' => 'Manager',
      'admin' => 'Admin',
      'brochettier' => 'Brochettier',
      null => null,
      final autre => autre,
    };
    return [serveuse ?? 'Inconnu', if (role != null) '($role)'].join(' ');
  }

  final String id;
  final int? numero;
  final TypeCommande type;
  final String? numTable;
  final StatutCommande statut;
  final DateTime creeLe;
  final String? serveuse;
  final List<LigneCuisine> lignes;

  /// Historique : heure à laquelle le poste a terminé (dernier article prêt).
  final DateTime? termineLe;

  /// Lignes du poste (null ou vide = tous les postes).
  List<LigneCuisine> lignesDuPoste(Set<String>? activites) => activites == null || activites.isEmpty
      ? lignes
      : lignes.where((l) => activites.contains(l.activiteId)).toList();

  /// Colonne du KDS pour ce poste, déduite des lignes qui le concernent.
  StatutCuisine etapePour(Set<String>? activites) => etapeDe(lignesDuPoste(activites));

  /// Toute la commande est prête : elle peut être remise au client.
  bool get remisable => statut == StatutCommande.prete;

  /// Applique un statut à des lignes (null = toutes) et recalcule le statut
  /// de la commande — même règle que `maj_statut_cuisine` côté serveur.
  CommandeCuisine avecStatutLignes(StatutCuisine s, [Iterable<String>? ids]) {
    final cibles = ids?.toSet();
    final nouvelles = [
      for (final l in lignes) cibles == null || cibles.contains(l.id) ? l.avecStatut(s) : l,
    ];
    return _copier(lignes: nouvelles, statut: statutCommandeDe(nouvelles));
  }

  CommandeCuisine servie() => _copier(statut: StatutCommande.servie);

  static StatutCuisine etapeDe(List<LigneCuisine> lignes) {
    if (lignes.isNotEmpty && lignes.every((l) => l.statut == StatutCuisine.prete)) {
      return StatutCuisine.prete;
    }
    if (lignes.any((l) => l.statut != StatutCuisine.enAttente)) {
      return StatutCuisine.enPreparation;
    }
    return StatutCuisine.enAttente;
  }

  static StatutCommande statutCommandeDe(List<LigneCuisine> lignes) => switch (etapeDe(lignes)) {
        StatutCuisine.prete => StatutCommande.prete,
        StatutCuisine.enPreparation => StatutCommande.enCuisine,
        StatutCuisine.enAttente => StatutCommande.enAttente,
      };

  CommandeCuisine _copier({List<LigneCuisine>? lignes, StatutCommande? statut}) => CommandeCuisine(
        id: id,
        numero: numero,
        type: type,
        numTable: numTable,
        statut: statut ?? this.statut,
        creeLe: creeLe,
        serveuse: serveuse,
        lignes: lignes ?? this.lignes,
        termineLe: termineLe,
        emetteurRole: emetteurRole,
        total: total,
      );

  @override
  List<Object?> get props =>
      [id, numero, type, numTable, statut, creeLe, serveuse, lignes, termineLe, emetteurRole, total];
}

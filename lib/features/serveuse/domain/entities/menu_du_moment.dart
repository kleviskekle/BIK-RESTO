import 'package:equatable/equatable.dart';

import 'suggestion.dart';

/// Article tel qu'affiché sur l'écran Top (visuel réel ou généré).
class ArticleVisuel extends Equatable {
  const ArticleVisuel({
    required this.produitId,
    required this.nom,
    required this.prix,
    this.imageUrl,
    this.famille = FamilleArticle.autre,
    this.activiteNom,
  });

  final String produitId;
  final String nom;
  final int prix;
  final String? imageUrl;
  final FamilleArticle famille;

  /// Activité de la carte (RESTAURANT, BIERES, GLACES...) : sert aux filtres.
  final String? activiteNom;

  @override
  List<Object?> get props => [produitId, nom, prix, imageUrl, famille, activiteNom];
}

/// Genre de mélange proposé par le moteur (migration 093). Le serveur ne
/// propose plus de glace dans les menus (payées à part) : [dessert] reste
/// seulement pour lire une réponse ancienne.
enum GenreMenu { duo, biere, boisson, dessert, trio }

/// Façon dont le menu se vend, d'après les ventes réelles (migration 093) :
/// pas de bière dans un menu à emporter.
enum ModeMenu {
  surPlace('Sur place'),
  emporter('À emporter');

  const ModeMenu(this.libelle);
  final String libelle;
}

/// Menu du moment calculé par le moteur (RPC menus_du_moment) : un plat
/// très vendu + ce qui l'accompagne le mieux (accompagnement, bière, boisson
/// ou menu complet), stock et marge vérifiés. Vendu au prix normal,
/// commission dédiée pour la serveuse.
class MenuDuMoment extends Equatable {
  const MenuDuMoment({
    required this.plat,
    required this.items,
    required this.repasComplet,
    required this.prixMenu,
    required this.commissionFcfa,
    this.tauxConversionPercent = 0,
    this.genre,
    this.titre,
    this.mode,
  });

  final ArticleVisuel plat;
  final List<ArticleVisuel> items;
  final bool repasComplet;
  final int prixMenu;
  final int commissionFcfa;
  final int tauxConversionPercent;

  /// Absent avec une base antérieure à la migration 093.
  final GenreMenu? genre;

  /// Titre du mélange (« Plat + bière »...) donné par le serveur.
  final String? titre;

  /// Sur place ou à emporter (absent avant la migration 093).
  final ModeMenu? mode;

  List<ArticleVisuel> get tous => [plat, ...items];

  /// Titre affiché : celui du serveur, sinon l'ancien libellé.
  String get libelle {
    final t = titre?.trim();
    if (t != null && t.isNotEmpty) return t;
    return repasComplet ? 'Menu complet' : 'Duo gagnant';
  }

  /// Le menu contient un article de cette activité (filtres de l'écran Top).
  bool contientActivite(String activite) =>
      tous.any((a) => a.activiteNom != null && a.activiteNom == activite);

  @override
  List<Object?> get props =>
      [plat, items, repasComplet, prixMenu, commissionFcfa, tauxConversionPercent, genre, titre, mode];
}

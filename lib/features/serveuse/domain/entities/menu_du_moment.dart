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
  });

  final String produitId;
  final String nom;
  final int prix;
  final String? imageUrl;
  final FamilleArticle famille;

  @override
  List<Object?> get props => [produitId, nom, prix, imageUrl, famille];
}

/// Menu du moment calculé par le moteur (RPC menus_du_moment) : un plat
/// très vendu + les articles qui l'accompagnent le mieux (stock et marge
/// vérifiés). Vendu au prix normal, commission dédiée pour la serveuse.
class MenuDuMoment extends Equatable {
  const MenuDuMoment({
    required this.plat,
    required this.items,
    required this.repasComplet,
    required this.prixMenu,
    required this.commissionFcfa,
    this.tauxConversionPercent = 0,
  });

  final ArticleVisuel plat;
  final List<ArticleVisuel> items;
  final bool repasComplet;
  final int prixMenu;
  final int commissionFcfa;
  final int tauxConversionPercent;

  List<ArticleVisuel> get tous => [plat, ...items];

  @override
  List<Object?> get props => [plat, items, repasComplet, prixMenu, commissionFcfa, tauxConversionPercent];
}

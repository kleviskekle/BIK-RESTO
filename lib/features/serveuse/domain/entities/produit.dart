import 'package:equatable/equatable.dart';

class Produit extends Equatable {
  const Produit({
    required this.id,
    required this.nom,
    required this.prix,
    required this.activiteId,
    required this.activiteNom,
    this.suiviStock = false,
    this.stock = 0,
    this.imageUrl,
    this.sansPreparation = false,
  });

  /// Catégorie vendue directement au comptoir (Bar, Glacier...) : jamais
  /// envoyée en préparation. Seuls Fast-Food (cuisine) et Brochettes (grill)
  /// partent sur un écran de préparation.
  final bool sansPreparation;

  /// URL ou chemin local de la miniature ; null = vignette par défaut.
  final String? imageUrl;

  final String id;
  final String nom;

  /// Prix de vente en FCFA (sans décimales).
  final int prix;
  final String activiteId;
  final String activiteNom;
  final bool suiviStock;
  final int stock;

  bool get disponible => !suiviStock || stock > 0;

  /// Quantité maximale commandable (null = illimitée).
  int? get quantiteMax => suiviStock ? stock : null;

  @override
  List<Object?> get props =>
      [id, nom, prix, activiteId, activiteNom, suiviStock, stock, imageUrl, sansPreparation];
}

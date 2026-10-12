import 'package:equatable/equatable.dart';

enum PrinterTarget {
  kitchen,
  bar,
  caisse;

  static PrinterTarget depuisCode(String? code) => switch (code) {
        'bar' => bar,
        'caisse' => caisse,
        _ => kitchen,
      };
}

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
    this.printerTarget = PrinterTarget.kitchen,
    this.codeBarre,
  });

  /// Catégorie vendue directement au comptoir (Bar, Glacier...) : jamais
  /// envoyée en préparation. Seuls Fast-Food (cuisine) et Brochettes (grill)
  /// partent sur un écran de préparation.
  final bool sansPreparation;

  final String? imageUrl;

  final String id;
  final String nom;

  /// Prix de vente en FCFA (sans décimales).
  final int prix;
  final String activiteId;
  final String activiteNom;
  final bool suiviStock;
  final int stock;

  /// Destination d'impression thermique.
  final PrinterTarget printerTarget;

  /// Code-barres (EAN-8, EAN-13, QR…) ; null si non renseigné.
  final String? codeBarre;

  bool get disponible => !suiviStock || stock > 0;

  int? get quantiteMax => suiviStock ? stock : null;

  @override
  List<Object?> get props =>
      [id, nom, prix, activiteId, activiteNom, suiviStock, stock, imageUrl, sansPreparation, printerTarget, codeBarre];
}

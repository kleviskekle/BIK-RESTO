import 'package:flutter/material.dart';

/// Couleur d'identité d'une catégorie (activité), validée avec le script de
/// palette (daltonisme, contraste, toutes paires) :
///   Bar #0284C7 · Brochettes #991B1B · Fast-Food #EA580C · Glacier #7C3AED
///   · Mini-Market #DB2777
/// La couleur marque la catégorie (liseré, pastille, boutons) ; le nom de la
/// catégorie est toujours affiché à côté, et les textes restent en couleur
/// de texte.
class CouleurCategorie {
  const CouleurCategorie({required this.accent, required this.fond, required this.icone});

  /// Couleur d'identité (liseré, pastille, boutons − / +).
  final Color accent;

  /// Teinte pâle de fond de tuile (thèmes clairs).
  final Color fond;
  final IconData icone;

  static const _fastFood =
      CouleurCategorie(accent: Color(0xFFEA580C), fond: Color(0xFFFFEDD5), icone: Icons.lunch_dining);
  static const _bar =
      CouleurCategorie(accent: Color(0xFF0284C7), fond: Color(0xFFE0F2FE), icone: Icons.local_bar);
  static const _glacier = CouleurCategorie(
      accent: Color(0xFF7C3AED), fond: Color(0xFFD9F7EA), icone: Icons.icecream); // violet / menthe
  static const _brochettes =
      CouleurCategorie(accent: Color(0xFF991B1B), fond: Color(0xFFFEE2E2), icone: Icons.outdoor_grill);
  static const _miniMarket =
      CouleurCategorie(accent: Color(0xFFDB2777), fond: Color(0xFFFCE7F3), icone: Icons.storefront);
  static const _autre =
      CouleurCategorie(accent: Color(0xFF64748B), fond: Color(0xFFF1F5F9), icone: Icons.category_outlined);

  static CouleurCategorie pour(String activite) {
    final a = activite.toLowerCase();
    if (a.startsWith('fast')) return _fastFood;
    if (a.startsWith('bar')) return _bar;
    if (a.startsWith('glac')) return _glacier;
    if (a.startsWith('broch')) return _brochettes;
    if (a.startsWith('mini')) return _miniMarket;
    return _autre;
  }
}

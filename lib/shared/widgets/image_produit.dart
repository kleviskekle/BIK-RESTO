import 'package:flutter/material.dart';

import '../../core/theme/couleurs_categories.dart';

/// Miniature d'un produit. Accepte une URL (Supabase Storage ou autre) ou un
/// chemin local d'application (« assets/images/... »). Sans image, pendant le
/// chargement ou si l'image est introuvable : vignette par défaut aux couleurs
/// et à l'icône de la catégorie (jamais d'erreur à l'écran).
class ImageProduit extends StatelessWidget {
  const ImageProduit({
    super.key,
    required this.url,
    required this.activite,
    this.taille = 52,
    this.rayon = 10,
  });

  final String? url;
  final String activite;
  final double taille;
  final double rayon;

  @override
  Widget build(BuildContext context) {
    final lien = url?.trim() ?? '';
    final Widget contenu;
    if (lien.isEmpty) {
      contenu = _VignetteParDefaut(activite: activite, taille: taille);
    } else if (lien.startsWith('assets/')) {
      contenu = Image.asset(
        lien,
        width: taille,
        height: taille,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _VignetteParDefaut(activite: activite, taille: taille),
      );
    } else {
      contenu = Image.network(
        lien,
        width: taille,
        height: taille,
        fit: BoxFit.cover,
        // Miniature : on décode en petit pour économiser la mémoire.
        cacheWidth: (taille * MediaQuery.devicePixelRatioOf(context)).round(),
        loadingBuilder: (_, enfant, progression) =>
            progression == null ? enfant : _VignetteParDefaut(activite: activite, taille: taille),
        errorBuilder: (_, __, ___) => _VignetteParDefaut(activite: activite, taille: taille),
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(rayon), child: contenu);
  }
}

class _VignetteParDefaut extends StatelessWidget {
  const _VignetteParDefaut({required this.activite, required this.taille});

  final String activite;
  final double taille;

  @override
  Widget build(BuildContext context) {
    final c = CouleurCategorie.pour(activite);
    return Container(
      key: const ValueKey('vignette-par-defaut'),
      width: taille,
      height: taille,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.fond, Color.alphaBlend(c.accent.withValues(alpha: 0.25), c.fond)],
        ),
      ),
      child: Icon(c.icone, color: c.accent, size: taille * 0.5),
    );
  }
}

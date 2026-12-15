import 'package:flutter/material.dart';

import '../../domain/entities/menu_du_moment.dart';
import '../../domain/entities/suggestion.dart';

/// Visuels de l'écran Top : photo réelle si disponible, sinon une
/// « assiette » générée (dégradé + emoji déduits du nom et de la famille).
/// Pour un menu, montage automatique du plat et de ses accompagnements.

final _emojiRegex = RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true);

/// Emoji représentatif d'un article (celui du nom s'il y en a un).
String emojiArticle(String nom, FamilleArticle famille) {
  final m = _emojiRegex.firstMatch(nom);
  if (m != null) return m.group(0)!;
  final n = nom.toLowerCase();
  bool a(List<String> mots) => mots.any(n.contains);
  if (a(['bière', 'biere', 'beaufort', 'castel', 'pils', '33 ', 'guinness', 'mützig', 'mutzig'])) return '🍺';
  if (a(['vin', 'rosé', 'champagne'])) return '🍷';
  if (a(['cocktail', 'mojito'])) return '🍹';
  if (a(['jus', 'bissap', 'gingembre'])) return '🧃';
  if (a(['eau', 'tangui', 'supermont'])) return '💧';
  if (a(['café', 'cafe', 'thé', 'the '])) return '☕';
  if (a(['coca', 'fanta', 'sprite', 'top ', 'soda', 'djino', 'vimto'])) return '🥤';
  if (a(['frite', 'pomme'])) return '🍟';
  if (a(['plantain', 'alloco', 'miondo', 'bâton', 'baton', 'manioc'])) return '🍌';
  if (a(['riz'])) return '🍚';
  if (a(['poulet', 'poulet', 'aile', 'cuisse'])) return '🍗';
  if (a(['poisson', 'bar ', 'capitaine', 'maquereau', 'sole'])) return '🐟';
  if (a(['brochette', 'soya', 'suya'])) return '🍢';
  if (a(['porc', 'boeuf', 'bœuf', 'viande', 'côte', 'cote'])) return '🥩';
  if (a(['burger'])) return '🍔';
  if (a(['pizza'])) return '🍕';
  if (a(['spaghetti', 'pâte', 'pate'])) return '🍝';
  if (a(['salade'])) return '🥗';
  if (a(['shawarma', 'wrap'])) return '🌯';
  if (a(['glace', 'gâteau', 'gateau', 'crêpe', 'crepe'])) return '🍰';
  return switch (famille) {
    FamilleArticle.boisson => '🥤',
    FamilleArticle.accompagnement => '🍟',
    FamilleArticle.plat => '🍽️',
    FamilleArticle.dessert => '🍰',
    FamilleArticle.snack => '🥪',
    FamilleArticle.autre => '🍴',
  };
}

/// Famille déduite du nom d'activité / d'article (classement Top, qui ne
/// renvoie pas la famille).
FamilleArticle familleDepuisNoms(String activite, String nom) {
  final n = '${activite.toLowerCase()} ${nom.toLowerCase()}';
  bool a(List<String> mots) => mots.any(n.contains);
  if (a(['boisson', 'bière', 'biere', 'bar', 'jus', 'soda', 'cocktail', 'vin', 'eau', 'drink'])) {
    return FamilleArticle.boisson;
  }
  if (a(['dessert', 'glace', 'gâteau', 'crêpe'])) return FamilleArticle.dessert;
  if (a(['frite', 'plantain', 'alloco', 'riz', 'accompagnement', 'miondo', 'bâton'])) {
    return FamilleArticle.accompagnement;
  }
  return FamilleArticle.plat;
}

List<Color> _degrade(FamilleArticle f) => switch (f) {
      FamilleArticle.boisson => const [Color(0xFFE0F2FE), Color(0xFFBAE6FD)],
      FamilleArticle.accompagnement => const [Color(0xFFFEF9C3), Color(0xFFFDE68A)],
      FamilleArticle.dessert => const [Color(0xFFFCE7F3), Color(0xFFFBCFE8)],
      FamilleArticle.plat => const [Color(0xFFFFEDD5), Color(0xFFFED7AA)],
      _ => const [Color(0xFFF4F4F5), Color(0xFFE4E4E7)],
    };

/// Article rond façon « assiette » : photo ou visuel généré.
class VisuelArticle extends StatelessWidget {
  const VisuelArticle({
    super.key,
    required this.nom,
    required this.famille,
    this.imageUrl,
    this.taille = 96,
  });

  VisuelArticle.depuis(ArticleVisuel a, {super.key, this.taille = 96})
      : nom = a.nom,
        famille = a.famille,
        imageUrl = a.imageUrl;

  final String nom;
  final FamilleArticle famille;
  final String? imageUrl;
  final double taille;

  @override
  Widget build(BuildContext context) {
    final genere = _Genere(nom: nom, famille: famille, taille: taille);
    final url = imageUrl;
    return Container(
      width: taille,
      height: taille,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: taille * 0.04),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: taille * 0.16,
            offset: Offset(0, taille * 0.06),
          ),
        ],
      ),
      child: ClipOval(
        child: url == null || url.isEmpty
            ? genere
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => genere,
                loadingBuilder: (_, child, p) => p == null ? child : genere,
              ),
      ),
    );
  }
}

class _Genere extends StatelessWidget {
  const _Genere({required this.nom, required this.famille, required this.taille});
  final String nom;
  final FamilleArticle famille;
  final double taille;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(colors: _degrade(famille), radius: 0.9),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // liseré d'assiette
          Container(
            width: taille * 0.78,
            height: taille * 0.78,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.55),
            ),
          ),
          Text(emojiArticle(nom, famille), style: TextStyle(fontSize: taille * 0.42)),
        ],
      ),
    );
  }
}

/// Visuel généré d'un menu : plat en grand, accompagnements en cascade,
/// sur un fond chaud, avec le ruban « MENU COMPLET » / « DUO ».
class VisuelMenu extends StatelessWidget {
  const VisuelMenu({super.key, required this.menu, this.hauteur = 150});

  final MenuDuMoment menu;
  final double hauteur;

  @override
  Widget build(BuildContext context) {
    final grand = hauteur * 0.78;
    final petit = hauteur * 0.5;
    return SizedBox(
      height: hauteur,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFF7ED), Color(0xFFFFEDD5), Color(0xFFFED7AA)],
          ),
        ),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              right: -hauteur * 0.25,
              top: -hauteur * 0.3,
              child: Container(
                width: hauteur,
                height: hauteur,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFF97316).withValues(alpha: 0.10),
                ),
              ),
            ),
            Positioned(
              left: 14,
              top: (hauteur - grand) / 2 + 6,
              child: VisuelArticle.depuis(menu.plat, taille: grand),
            ),
            for (var i = 0; i < menu.items.length && i < 3; i++)
              Positioned(
                left: 14 + grand * 0.78 + i * petit * 0.72,
                top: i.isEven ? hauteur * 0.14 : hauteur * 0.42,
                child: VisuelArticle.depuis(menu.items[i], taille: petit),
              ),
            Positioned(
              left: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF97316),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  menu.repasComplet ? 'MENU COMPLET' : 'DUO GAGNANT',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

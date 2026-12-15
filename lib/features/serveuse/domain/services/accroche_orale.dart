import '../../../../core/utils/fcfa.dart';
import '../entities/suggestion.dart';

/// Génère une phrase d'accroche courte et naturelle, prête à être dite au
/// client par la serveuse, adaptée au type d'article, au plat déjà commandé,
/// au moment du service et au combiné éventuel.
///
/// Plusieurs formulations par cas : la variante change chaque jour et selon
/// l'article (rotation), pour que la serveuse ne répète pas toujours la même
/// phrase.
abstract final class AccrocheOrale {
  static String generer(SuggestionProduit s, {DateTime? maintenant}) =>
      _majuscule(_generer(s, maintenant ?? DateTime.now()));

  static String _generer(SuggestionProduit s, DateTime maintenant) {
    final jour = maintenant.difference(DateTime(2024)).inDays;
    final graine = (s.produitId.hashCode ^ (s.declencheurId?.hashCode ?? 0)) + jour;
    String choisir(List<String> variantes) => variantes[graine.abs() % variantes.length];

    final avecPlat = _avecDeclencheur(s.declencheurNom, s.declencheurFamille);
    final combo = s.combo;

    // ── Combiné ──────────────────────────────────────────────────────────
    if (combo != null && combo.items.isNotEmpty) {
      final liste = _enumerer([for (final i in combo.items) _article(i.nom, i.famille)]);
      final prix = Fcfa.formater(combo.prixTotal);
      if (combo.repasComplet) {
        return choisir([
          '$avecPlat, je vous fais le repas complet : $liste pour $prix — ça vous va ?',
          'Pour $prix de plus, je complète $_votreRepas avec $liste — je vous mets ça ?',
        ]);
      }
      return choisir([
        '$avecPlat, $liste à $prix — je vous l\'apporte avec ?',
        'Je vous propose $liste avec ça, $prix — ça vous tente ?',
      ]);
    }

    final prix = Fcfa.formater(s.prix);
    final art = _article(s.nom, s.famille);

    // ── Heure de pointe : phrase courte, service rapide ──────────────────
    if (s.contexte == ContexteService.pointe &&
        s.famille != FamilleArticle.plat) {
      return choisir([
        '$art à $prix, c\'est servi tout de suite — je l\'ajoute ?',
        '$avecPlat, $art à $prix ? C\'est prêt en un instant.',
      ]);
    }

    switch (s.famille) {
      case FamilleArticle.boisson:
        return choisir([
          '$avecPlat, $art bien fraîche à $prix — je vous l\'apporte ?',
          'Et pour boire, $art à $prix — je vous la sers avec ?',
        ]);
      case FamilleArticle.accompagnement:
        return choisir([
          '$avecPlat, $art part à $prix — je vous en mets une portion ?',
          '$art à $prix pour accompagner, ça vous dit ?',
        ]);
      case FamilleArticle.dessert:
        return choisir([
          'Pour finir en douceur, $art à $prix — je vous en garde un ?',
          'Une petite douceur ? $art à $prix.',
        ]);
      case FamilleArticle.plat:
        if (s.contexte == ContexteService.soiree && s.prix >= 4000) {
          return choisir([
            'Ce soir, beaucoup prennent $art à partager, $prix — ça vous tente ?',
            'À partager entre vous, $art à $prix — je le lance en cuisine ?',
          ]);
        }
        return choisir([
          'Pour compléter, $art à $prix — je vous le prépare ?',
          'Vous avez goûté $art ? $prix, il est très demandé.',
        ]);
      case FamilleArticle.snack:
      case FamilleArticle.autre:
        if (s.boostMotif == 'nouveau') {
          return 'Nouveau chez nous : $art à $prix — vous voulez goûter ?';
        }
        return choisir([
          '$avecPlat, $art à $prix — cela vous tente ?',
          'Nos clients prennent souvent $art avec ça, à $prix — je l\'ajoute ?',
        ]);
    }
  }

  static const _votreRepas = 'votre repas';

  /// « Avec votre grillade », « Avec votre poisson », « Avec votre bière »…
  static String _avecDeclencheur(String? nom, FamilleArticle famille) {
    final n = (nom ?? '').toLowerCase();
    bool a(List<String> mots) => mots.any(n.contains);
    final cible = switch (famille) {
      FamilleArticle.boisson => a(['bière', 'biere', 'pils', 'castel', 'beaufort', 'guiness', 'lager', 'doppel'])
          ? 'votre bière'
          : 'votre boisson',
      _ when a(['brochette', 'grill', 'pintade', 'poulet', 'pilon', 'ails', 'aile', 'djinkoum', 'pinon']) =>
        'votre grillade',
      _ when a(['poisson', 'akpan']) => 'votre poisson',
      _ when a(['pizza']) => 'votre pizza',
      _ when a(['burger']) => 'votre burger',
      _ when a(['shawarma', 'chawarma', 'shwarma']) => 'votre shawarma',
      _ when a(['spaghetti']) => 'vos spaghettis',
      _ when a(['riz']) => 'votre riz',
      _ => 'votre plat',
    };
    return 'Avec $cible';
  }

  /// « nos frites simples » → nom lisible avec article indéfini.
  static String _article(String nom, FamilleArticle famille) {
    final lisible = nomLisible(nom);
    final propre = lisible[0].toLowerCase() + lisible.substring(1);
    final feminin = RegExp(r'^(frite|salade|bière|biere|glace|omelette|pizza|brochette|saucisse|boisson|canette)',
            caseSensitive: false)
        .hasMatch(propre);
    if (famille == FamilleArticle.boisson && !feminin) return 'un $propre';
    return feminin ? 'une $propre' : 'un $propre';
  }

  /// Retire émojis / symboles en tête et passe les noms en MAJUSCULES en
  /// casse de phrase : « 🍟 FRITE SIMPLE » → « Frite simple ».
  static String nomLisible(String nom) {
    final sansSymboles = nom.replaceAll(RegExp(r'[^\p{L}\p{N}\s\-\+\x27]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (sansSymboles.isEmpty) return nom.trim();
    final toutMaj = sansSymboles == sansSymboles.toUpperCase();
    final base = toutMaj ? sansSymboles.toLowerCase() : sansSymboles;
    return base[0].toUpperCase() + base.substring(1);
  }

  static String _majuscule(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static String _enumerer(List<String> elements) {
    if (elements.length <= 1) return elements.join();
    return '${elements.sublist(0, elements.length - 1).join(', ')} et ${elements.last}';
  }
}

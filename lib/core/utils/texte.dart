/// Outils de texte pour la recherche.
abstract final class Texte {
  static const _avec = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæÀÂÄÁÃÅÇÉÈÊËÍÌÎÏÑÓÒÔÖÕÚÙÛÜÝŸŒÆ';
  static const _sans = 'aaaaaaceeeeiiiinooooouuuuyyoaAAAAAACEEEEIIIINOOOOOUUUUYYOA';

  /// Minuscules sans accents : « Bière » -> « biere ».
  static String normaliser(String s) {
    final tampon = StringBuffer();
    for (final c in s.split('')) {
      final i = _avec.indexOf(c);
      tampon.write(i < 0 ? c : _sans[i]);
    }
    return tampon.toString().toLowerCase().trim();
  }

  /// Vrai si [texte] contient tous les mots de [recherche] (ordre libre,
  /// sans tenir compte des accents ni des majuscules).
  static bool correspond(String texte, String recherche) {
    final mots = normaliser(recherche).split(RegExp(r'\s+')).where((m) => m.isNotEmpty);
    final cible = normaliser(texte);
    return mots.every(cible.contains);
  }
}

/// Suggestion d'émojis pour les produits du catalogue, à partir de mots-clés
/// du nom (« Pizza Sicilienne » -> 🍕 🧀 🇮🇹). L'émoji choisi est enregistré
/// dans le nom : il s'affiche partout (carte, prise de commande, tickets
/// cuisine, caisse, historique) sans champ supplémentaire.
library;

/// Mots-clés (minuscules, sans accents) -> émojis, le premier est le principal.
/// Un mot-clé correspond au début d'un mot du nom (« burgers », « ailes »).
const Map<String, List<String>> motsClesEmojis = {
  // Fast-food
  'pizza': ['🍕', '🧀', '🇮🇹'],
  'burger': ['🍔', '🍟'],
  'hamburger': ['🍔', '🍟'],
  'cheese': ['🍔', '🧀'],
  'chawarma': ['🌯'],
  'shawarma': ['🌯'],
  'kebab': ['🌯', '🥙'],
  'tacos': ['🌮'],
  'wrap': ['🌯'],
  'sandwich': ['🥪'],
  'hot dog': ['🌭'],
  'hotdog': ['🌭'],
  'panini': ['🥪'],
  'omelette': ['🍳'],
  'oeuf': ['🥚', '🍳'],
  'salade': ['🥗'],
  'spaghetti': ['🍝'],
  'pates': ['🍝'],
  'riz': ['🍚'],
  'attieke': ['🍚', '🐟'],
  'garba': ['🍚', '🐟'],
  'soupe': ['🍲'],
  'sauce': ['🍲'],
  'foutou': ['🍲'],
  'fromage': ['🧀'],
  'pain': ['🥖'],
  // Volaille, viandes, grillades
  'poulet': ['🍗', '🐔'],
  'ailes': ['🍗'],
  'aile': ['🍗'],
  'pilon': ['🍗'],
  'pintade': ['🍗'],
  'nugget': ['🍗'],
  'brochette': ['🍢', '🔥'],
  'grillade': ['🍢', '🔥'],
  'grille': ['🍢', '🔥'],
  'soya': ['🍢', '🔥'],
  'viande': ['🥩'],
  'boeuf': ['🥩', '🐄'],
  'mouton': ['🥩', '🐑'],
  'porc': ['🥓', '🐖'],
  'saucisse': ['🌭'],
  'merguez': ['🌭'],
  'poisson': ['🐟'],
  'capitaine': ['🐟'],
  'tilapia': ['🐟'],
  'crevette': ['🍤'],
  // Accompagnements
  'frite': ['🍟'],
  'alloco': ['🍟', '🍌'],
  'banane': ['🍌'],
  'plantain': ['🍌'],
  'igname': ['🍠'],
  'patate': ['🍠'],
  'avocat': ['🥑'],
  // Boissons
  'biere': ['🍺', '🍻'],
  'flag': ['🍺'],
  'castel': ['🍺'],
  'heineken': ['🍺'],
  'guinness': ['🍺'],
  'beaufort': ['🍺'],
  'vin': ['🍷'],
  'champagne': ['🍾', '🥂'],
  'whisky': ['🥃'],
  'rhum': ['🥃'],
  'liqueur': ['🥃'],
  'cocktail': ['🍹', '🍸'],
  'mojito': ['🍹', '🍃'],
  'jus': ['🧃', '🍹'],
  'bissap': ['🧃', '🌺'],
  'gingembre': ['🧃', '🫚'],
  'tamarin': ['🧃'],
  'orange': ['🍊', '🧃'],
  'ananas': ['🍍', '🧃'],
  'mangue': ['🥭'],
  'citron': ['🍋'],
  'eau': ['💧'],
  'soda': ['🥤'],
  'coca': ['🥤'],
  'fanta': ['🥤'],
  'sprite': ['🥤'],
  'cafe': ['☕'],
  'expresso': ['☕'],
  'the': ['🍵'],
  'lait': ['🥛'],
  'milkshake': ['🥤', '🍦'],
  'smoothie': ['🥤', '🍓'],
  // Desserts
  'glace': ['🍦', '🍨'],
  'sorbet': ['🍧'],
  'vanille': ['🍦'],
  'chocolat': ['🍫'],
  'fraise': ['🍓'],
  'dessert': ['🍰', '🍦'],
  'gateau': ['🍰', '🎂'],
  'crepe': ['🥞'],
  'gaufre': ['🧇'],
  'yaourt': ['🥛'],
  'fruit': ['🍉', '🍍'],
  'pasteque': ['🍉'],
  'coco': ['🥥'],
};

/// Repli sur la catégorie quand le nom ne contient aucun mot-clé.
const Map<String, List<String>> _categoriesEmojis = {
  'glacier': ['🍦', '🍨'],
  'fast': ['🍔', '🍟'],
  'bar': ['🍺', '🍹'],
  'boisson': ['🥤', '🧃'],
  'brochette': ['🍢', '🔥'],
  'grill': ['🍢', '🔥'],
  'dessert': ['🍰', '🍦'],
  'cuisine': ['🍲'],
};

/// Tous les émojis connus, pour le sélecteur complet.
List<String> get tousLesEmojis {
  final tous = <String>[];
  for (final l in motsClesEmojis.values) {
    for (final e in l) {
      if (!tous.contains(e)) tous.add(e);
    }
  }
  return tous;
}

/// Suggestions du nom, sinon de la catégorie.
List<String> suggererEmojisProduit(String nom, String categorie, {int max = 6}) {
  final duNom = suggererEmojis(nom, max: max);
  if (duNom.isNotEmpty) return duNom;
  final c = normaliserPourEmojis(categorie);
  for (final e in _categoriesEmojis.entries) {
    if (c.contains(e.key)) return e.value;
  }
  return const [];
}

/// Minuscules, sans accents ni émojis : base de la recherche des mots-clés.
String normaliserPourEmojis(String texte) {
  const accents = {
    'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ç': 'c', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'î': 'i', 'ï': 'i', 'í': 'i', 'ô': 'o', 'ö': 'o', 'ó': 'o', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u',
    'ÿ': 'y', 'œ': 'oe', 'æ': 'ae', '’': "'",
  };
  final b = StringBuffer();
  for (final r in texte.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    b.write(accents[c] ?? (_estEmoji(r) ? ' ' : c));
  }
  return b.toString();
}

/// Émojis suggérés pour un nom (principal du 1er mot-clé trouvé en tête),
/// sans doublon, au plus [max].
List<String> suggererEmojis(String nom, {int max = 6}) {
  final texte = normaliserPourEmojis(nom);
  final mots = texte.split(RegExp(r"[^a-z0-9]+")).where((m) => m.isNotEmpty).toList();
  // Ordre d'apparition dans le nom : « Pizza poulet » -> 🍕 d'abord.
  final trouves = <(int, List<String>)>[];
  motsClesEmojis.forEach((cle, emojis) {
    int? position;
    if (cle.contains(' ')) {
      final i = texte.indexOf(cle);
      if (i >= 0) position = texte.substring(0, i).split(' ').length - 1;
    } else {
      for (var i = 0; i < mots.length; i++) {
        if (mots[i].startsWith(cle) && mots[i].length - cle.length <= 2) {
          position = i;
          break;
        }
      }
    }
    if (position != null) trouves.add((position, emojis));
  });
  trouves.sort((a, b) => a.$1.compareTo(b.$1));
  final resultat = <String>[];
  // Principaux d'abord, puis les compléments.
  for (final (_, emojis) in trouves) {
    if (!resultat.contains(emojis.first)) resultat.add(emojis.first);
  }
  for (final (_, emojis) in trouves) {
    for (final e in emojis.skip(1)) {
      if (!resultat.contains(e)) resultat.add(e);
    }
  }
  return resultat.take(max).toList();
}

bool _estEmoji(int r) =>
    (r >= 0x1F000 && r <= 0x1FAFF) || // pictogrammes, drapeaux, teintes de peau
    (r >= 0x2600 && r <= 0x27BF) || // symboles divers, dingbats (☕)
    (r >= 0x2B00 && r <= 0x2BFF) ||
    (r >= 0x2300 && r <= 0x23FF) ||
    r == 0x200D || // liaison ZWJ
    r == 0xFE0F; // sélecteur de variante

/// Nom sans les émojis de début et de fin.
String nomSansEmoji(String nom) {
  final runes = nom.runes.toList();
  var debut = 0;
  var fin = runes.length;
  while (debut < fin && (_estEmoji(runes[debut]) || runes[debut] == 0x20)) {
    debut++;
  }
  while (fin > debut && (_estEmoji(runes[fin - 1]) || runes[fin - 1] == 0x20)) {
    fin--;
  }
  return String.fromCharCodes(runes.sublist(debut, fin));
}

/// Émoji en tête ou en fin de nom (null sinon).
String? emojiDuNom(String nom) {
  final t = nom.trim();
  final runes = t.runes.toList();
  if (runes.isEmpty) return null;
  if (_estEmoji(runes.first)) {
    var i = 0;
    while (i < runes.length && _estEmoji(runes[i])) {
      i++;
    }
    return String.fromCharCodes(runes.sublist(0, i));
  }
  if (_estEmoji(runes.last)) {
    var i = runes.length;
    while (i > 0 && _estEmoji(runes[i - 1])) {
      i--;
    }
    return String.fromCharCodes(runes.sublist(i));
  }
  return null;
}

/// Place [emoji] au début (« 🍕 Pizza ») ou à la fin (« Pizza 🍕 ») du nom,
/// en remplaçant l'émoji déjà présent.
String insererEmoji(String nom, String emoji, {bool debut = true}) {
  final base = nomSansEmoji(nom);
  if (base.isEmpty) return emoji;
  return debut ? '$emoji $base' : '$base $emoji';
}

/// Clé de tri alphabétique qui ignore l'émoji (« 🍕 Pizza » rangé à P).
String cleTriNom(String nom) => normaliserPourEmojis(nomSansEmoji(nom)).trim();

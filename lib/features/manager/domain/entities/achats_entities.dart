class CatalogueAchat {
  const CatalogueAchat({
    required this.id,
    required this.nom,
    required this.emoji,
    required this.ordre,
  });

  final String id;
  final String nom;
  final String emoji;
  final int ordre;
}

class CategorieAchat {
  const CategorieAchat({
    required this.id,
    required this.nom,
    required this.emoji,
    required this.predefinies,
    this.catalogueId,
    this.catalogueNom,
    this.catalogueEmoji,
  });

  final String id;
  final String nom;
  final String emoji;
  final bool predefinies;
  final String? catalogueId;
  final String? catalogueNom;
  final String? catalogueEmoji;
}

class Achat {
  const Achat({
    required this.id,
    required this.nom,
    required this.emoji,
    required this.categorieId,
    required this.montant,
    this.note,
    required this.acheteLe,
    this.catalogueId,
    this.catalogueNom,
    this.catalogueEmoji,
  });

  final String id;
  final String nom;
  final String emoji;
  final String categorieId;
  final int montant;
  final String? note;
  final DateTime acheteLe;
  final String? catalogueId;
  final String? catalogueNom;
  final String? catalogueEmoji;
}

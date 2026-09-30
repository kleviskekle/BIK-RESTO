class CategorieAchat {
  const CategorieAchat({
    required this.id,
    required this.nom,
    required this.emoji,
    required this.predefinies,
  });

  final String id;
  final String nom;
  final String emoji;
  final bool predefinies;
}

class Achat {
  const Achat({
    required this.id,
    required this.nom,
    required this.emoji,
    required this.montant,
    this.note,
    required this.acheteLe,
  });

  final String id;
  final String nom;
  final String emoji;
  final int montant;
  final String? note;
  final DateTime acheteLe;
}

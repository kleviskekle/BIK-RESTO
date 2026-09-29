/// Valeurs de `commandes.type_commande` (contrainte commandes_type_commande_check).
enum TypeCommande {
  surPlace('sur_place', 'Sur place'),
  emporter('livraison_emporter', 'À emporter');

  const TypeCommande(this.code, this.libelle);

  final String code;
  final String libelle;

  static TypeCommande depuisCode(String? code) =>
      values.firstWhere((t) => t.code == code, orElse: () => TypeCommande.surPlace);
}

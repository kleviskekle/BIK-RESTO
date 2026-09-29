/// Valeurs de `commandes.statut` (contrainte commandes_statut_check).
enum StatutCommande {
  enAttente('en_attente', 'Envoyée'),
  enCuisine('en_cuisine', 'En préparation'),
  prete('prete', 'Prête'),
  recuperee('recuperee', 'Récupérée'),
  servie('servie', 'Servie'),
  payee('payee', 'Payée'),
  annulee('annulee', 'Annulée');

  const StatutCommande(this.code, this.libelle);

  final String code;
  final String libelle;

  /// La commande est encore à l'écran de la cuisine.
  bool get visibleEnCuisine => this == enAttente || this == enCuisine || this == prete;

  static StatutCommande depuisCode(String? code) =>
      values.firstWhere((s) => s.code == code, orElse: () => StatutCommande.enAttente);
}

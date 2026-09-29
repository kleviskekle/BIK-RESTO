/// Valeurs de `commandes.mode_paiement` (contrainte commandes_mode_paiement_check).
enum ModePaiement {
  espece('espece', 'Espèces'),
  carte('carte', 'Carte'),
  mobileMoney('mobile_money', 'Mobile Money');

  const ModePaiement(this.code, this.libelle);

  final String code;
  final String libelle;

  /// Modes proposés à l'encaissement. « Carte » n'est plus proposé mais reste
  /// reconnu pour afficher les commandes déjà encaissées ainsi.
  static const proposes = [espece, mobileMoney];

  static ModePaiement? depuisCode(String? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

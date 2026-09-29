/// Rôle d'un employé : détermine l'interface ouverte après la connexion.
enum RoleEmploye {
  serveuse('Service'),
  cuisine('Cuisine'),
  brochettier('Brochettier'),
  manager('Manager'),
  admin('Administration'),
  inconnu('Rôle inconnu');

  const RoleEmploye(this.libelle);

  final String libelle;

  /// Valeur de `utilisateurs.role` en base (contrainte utilisateurs_role_check).
  String get code => switch (this) {
        RoleEmploye.serveuse => 'serveuse',
        RoleEmploye.cuisine => 'cuisinier',
        RoleEmploye.brochettier => 'brochettier',
        RoleEmploye.manager => 'manager',
        RoleEmploye.admin => 'admin',
        RoleEmploye.inconnu => '',
      };

  /// Rôles qu'un gestionnaire peut attribuer (règle identique côté serveur,
  /// fonction SQL peut_gerer_role) : le manager gère le service et la
  /// préparation, l'admin gère tous les comptes.
  static List<RoleEmploye> attribuablesPar(RoleEmploye gestionnaire) => switch (gestionnaire) {
        RoleEmploye.admin => const [serveuse, cuisine, brochettier, manager, admin],
        RoleEmploye.manager => const [serveuse, cuisine, brochettier],
        _ => const [],
      };

  /// Interprète la colonne texte `utilisateurs.role` avec tolérance
  /// (serveur / serveuse, gérant / manager, chef / cuisinier, etc.).
  static RoleEmploye depuisBase(String? valeur) {
    final v = (valeur ?? '').trim().toLowerCase();
    if (v.isEmpty) return RoleEmploye.inconnu;
    if (v.startsWith('serv')) return RoleEmploye.serveuse;
    if (v.contains('broch') || v.contains('grill')) return RoleEmploye.brochettier;
    if (v.contains('cuisin') || v.contains('chef') || v == 'kds') {
      return RoleEmploye.cuisine;
    }
    if (v.contains('manag') || v.contains('gerant') || v.contains('gérant') || v.contains('caiss')) {
      return RoleEmploye.manager;
    }
    if (v.contains('admin') || v.contains('propri') || v.contains('patron')) {
      return RoleEmploye.admin;
    }
    return RoleEmploye.inconnu;
  }
}

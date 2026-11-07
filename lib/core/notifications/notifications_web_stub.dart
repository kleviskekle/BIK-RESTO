/// Implémentation vide pour les plateformes non-web (mobile, desktop natif).
class NotificationsWeb {
  const NotificationsWeb._();

  static Future<void> demanderPermission() async {}
  static bool get permissionAccordee => false;
  static void afficher({required String titre, String? corps}) {}
}

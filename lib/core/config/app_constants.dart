abstract final class AppConstants {
  static const String nomApplication = 'BIK Resto';

  /// Signature officielle : « BIK Resto — Business Intelligence By Klevis ».
  static const String signature = 'Business Intelligence By Klevis';
  static const String nomComplet = '$nomApplication — $signature';

  /// Version affichée dans « À propos » (cf. pubspec.yaml).
  static const String version = '0.1.0';

  /// Longueur du code PIN employé : 4 à 6 chiffres (cf. migrations SQL 001 et 017).
  static const int pinMin = 4;
  static const int pinMax = 6;

  /// Numéro de téléphone : exactement 8 chiffres (cf. migration SQL 018).
  static const int longueurTelephone = 8;

  static const String devise = 'FCFA';
}

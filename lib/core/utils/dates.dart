/// Dates courtes en français, sans dépendre des données de locale d'intl.
abstract final class Dates {
  static const _mois = [
    'janv.',
    'févr.',
    'mars',
    'avr.',
    'mai',
    'juin',
    'juil.',
    'août',
    'sept.',
    'oct.',
    'nov.',
    'déc.',
  ];
  static const _jours = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];

  /// « 5 oct. »
  static String jourMois(DateTime d) => '${d.day} ${_mois[d.month - 1]}';

  /// « lun. 29 »
  static String jourSemaine(DateTime d) => '${_jours[d.weekday - 1]} ${d.day}';

  /// « lun. 29 sept. »
  static String complet(DateTime d) => '${_jours[d.weekday - 1]} ${d.day} ${_mois[d.month - 1]}';

  /// « nov. 2026 »
  static String moisAnnee(DateTime d) => '${_mois[d.month - 1]} ${d.year}';

  /// « T3 2026 »
  static String trimestre(DateTime d) => 'T${(d.month - 1) ~/ 3 + 1} ${d.year}';
}

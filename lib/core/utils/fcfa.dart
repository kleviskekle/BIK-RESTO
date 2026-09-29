import 'package:intl/intl.dart';

/// Formatage des montants en francs CFA (pas de décimales) : 12 500 FCFA
abstract final class Fcfa {
  static final NumberFormat _format = NumberFormat.decimalPattern('fr');

  static String formater(num montant) =>
      '${_format.format(montant.round())} FCFA'.replaceAll(RegExp('[  ]'), ' ');
}

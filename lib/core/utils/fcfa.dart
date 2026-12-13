import 'package:intl/intl.dart';

/// Formatage des montants en francs CFA (pas de décimales) : 12 500 FCFA
abstract final class Fcfa {
  static final NumberFormat _format = NumberFormat.decimalPattern('fr');

  static String formater(num montant) =>
      '${_format.format(montant.round())} FCFA'.replaceAll(RegExp('[   ]'), ' ');

  /// Version compacte pour badges : 1 500 → "+1,5k" ; 500 → "+500"
  static String compacter(num montant) {
    final v = montant.round();
    if (v >= 1000) {
      final k = v / 1000;
      final s = k == k.roundToDouble()
          ? k.toInt().toString()
          : k.toStringAsFixed(1);
      return '+${s}k';
    }
    return '+$v';
  }
}

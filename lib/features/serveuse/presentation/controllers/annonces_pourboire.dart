import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/pourboire.dart';

/// Un message d'encouragement à afficher à la serveuse.
class AnnoncePourboire {
  const AnnoncePourboire(this.titre, this.texte);
  final String titre;
  final String texte;

  @override
  String toString() => '$titre $texte';
}

/// Décide quels messages afficher, une seule fois par palier et par jour.
///
/// - palier du jour : quand les produits du jour atteignent le seuil ;
/// - ventes : quand les ventes encaissées du jour passent un nouveau multiple
///   du pas réglé par le manager (25 000, 50 000…). Seul le palier le plus
///   haut nouvellement atteint est annoncé.
///
/// Ce qui a déjà été annoncé est mémorisé sur l'appareil, par employé et par
/// jour (les clés des jours précédents sont effacées).
class AnnoncesPourboire {
  AnnoncesPourboire(this._prefs);

  final SharedPreferences _prefs;

  static const _prefixe = 'pourboire_annonces_';

  /// Messages à afficher maintenant pour [p] (et les note comme affichés).
  Future<List<AnnoncePourboire>> aAfficher(
    PourboireSolde p, {
    required String employeId,
    DateTime? maintenant,
  }) async {
    if (!p.eligible || p.montantParProduit <= 0) return const [];
    final jour = (maintenant ?? DateTime.now());
    final date = '${jour.year}-${jour.month.toString().padLeft(2, '0')}-${jour.day.toString().padLeft(2, '0')}';
    final cle = '$_prefixe${employeId}_$date';
    _purger(date);

    final etat = _prefs.getStringList(cle) ?? const ['0', '0'];
    final palierDejaAnnonce = etat.isNotEmpty && etat[0] == '1';
    final niveauDejaAnnonce = etat.length > 1 ? int.tryParse(etat[1]) ?? 0 : 0;

    final annonces = calculer(p, palierDejaAnnonce: palierDejaAnnonce, niveauDejaAnnonce: niveauDejaAnnonce);
    if (annonces.isNotEmpty) {
      await _prefs.setStringList(cle, [
        palierDejaAnnonce || p.palierAtteint ? '1' : '0',
        '${p.niveauVentes > niveauDejaAnnonce ? p.niveauVentes : niveauDejaAnnonce}',
      ]);
    }
    return annonces;
  }

  /// Règle pure (testée) : messages dus pour [p] selon ce qui a déjà été annoncé.
  static List<AnnoncePourboire> calculer(
    PourboireSolde p, {
    required bool palierDejaAnnonce,
    required int niveauDejaAnnonce,
  }) {
    if (!p.eligible || p.montantParProduit <= 0) return const [];
    return [
      if (p.palierAtteint && !palierDejaAnnonce)
        AnnoncePourboire(
          'Bravo, palier atteint !',
          'Vous avez dépassé ${p.palierProduits} produits aujourd\'hui. Maintenant, votre '
              'gain sur chaque produit sera de ${Fcfa.formater(p.montantAuDela)}.',
        ),
      if (p.niveauVentes > niveauDejaAnnonce)
        AnnoncePourboire(
          'Félicitations !',
          'Vous avez dépassé ${Fcfa.formater(p.niveauVentes * p.palierVentes)} de ventes '
              "aujourd'hui. Continuez comme ça, le prochain cap est à "
              '${Fcfa.formater((p.niveauVentes + 1) * p.palierVentes)} !',
        ),
    ];
  }

  /// Efface les mémos des jours précédents.
  void _purger(String date) {
    for (final k in _prefs.getKeys().toList()) {
      if (k.startsWith(_prefixe) && !k.endsWith('_$date')) _prefs.remove(k);
    }
  }
}

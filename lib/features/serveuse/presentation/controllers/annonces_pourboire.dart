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
/// - palier du jour : quand les produits du jour atteignent le seuil (un
///   palier par part : restaurant et bière) ;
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
    if (!p.eligible || !p.actif) return const [];
    final jour = (maintenant ?? DateTime.now());
    final date = '${jour.year}-${jour.month.toString().padLeft(2, '0')}-${jour.day.toString().padLeft(2, '0')}';
    final cle = '$_prefixe${employeId}_$date';
    _purger(date);

    // [palier restaurant annoncé, niveau de ventes annoncé, palier bière annoncé]
    final etat = _prefs.getStringList(cle) ?? const ['0', '0', '0'];
    final palierDejaAnnonce = etat.isNotEmpty && etat[0] == '1';
    final niveauDejaAnnonce = etat.length > 1 ? int.tryParse(etat[1]) ?? 0 : 0;
    final palierBiereDejaAnnonce = etat.length > 2 && etat[2] == '1';

    final annonces = calculer(
      p,
      palierDejaAnnonce: palierDejaAnnonce,
      niveauDejaAnnonce: niveauDejaAnnonce,
      palierBiereDejaAnnonce: palierBiereDejaAnnonce,
    );
    if (annonces.isNotEmpty) {
      await _prefs.setStringList(cle, [
        palierDejaAnnonce || p.restaurant.palierAtteint ? '1' : '0',
        '${p.niveauVentes > niveauDejaAnnonce ? p.niveauVentes : niveauDejaAnnonce}',
        palierBiereDejaAnnonce || (p.biere?.palierAtteint ?? false) ? '1' : '0',
      ]);
    }
    return annonces;
  }

  /// Règle pure (testée) : messages dus pour [p] selon ce qui a déjà été annoncé.
  /// Avec le pourboire en deux parts, chaque part a son propre palier du jour.
  static List<AnnoncePourboire> calculer(
    PourboireSolde p, {
    required bool palierDejaAnnonce,
    required int niveauDejaAnnonce,
    bool palierBiereDejaAnnonce = false,
  }) {
    if (!p.eligible || !p.actif) return const [];
    final r = p.restaurant;
    final b = p.biere;
    return [
      if (r.actif && r.palierAtteint && !palierDejaAnnonce)
        AnnoncePourboire(
          'Bravo, palier atteint !',
          p.separe
              ? 'Vous avez dépassé ${r.palierProduits} produits restaurant aujourd\'hui. Maintenant, '
                  'votre gain sur chaque produit restaurant sera de ${Fcfa.formater(r.montantAuDela)}.'
              : 'Vous avez dépassé ${r.palierProduits} produits aujourd\'hui. Maintenant, votre '
                  'gain sur chaque produit sera de ${Fcfa.formater(r.montantAuDela)}.',
        ),
      if (b != null && b.actif && b.palierAtteint && !palierBiereDejaAnnonce)
        AnnoncePourboire(
          'Bravo, palier bière atteint !',
          'Vous avez dépassé ${b.palierProduits} bières aujourd\'hui. Maintenant, votre '
              'gain sur chaque bière sera de ${Fcfa.formater(b.montantAuDela)}.',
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

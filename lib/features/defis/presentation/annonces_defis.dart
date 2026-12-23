import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/utils/fcfa.dart';
import '../domain/defi.dart';

enum TypeAnnonceDefi {
  /// Un défi vient de commencer (ou vient d'être créé en cours de route).
  nouveau,

  /// Plus que quelques ventes.
  proche,

  /// Dernières minutes du créneau, objectif pas atteint.
  dernieresMinutes,

  /// Une autre serveuse a gagné la course.
  pris,
}

/// Un rappel à montrer à la serveuse.
class AnnonceDefi {
  const AnnonceDefi(this.type, this.defi, this.titre, this.texte);

  final TypeAnnonceDefi type;
  final Defi defi;
  final String titre;
  final String texte;

  /// Clé mémorisée pour ne pas répéter le même rappel.
  String get cle => switch (type) {
        TypeAnnonceDefi.proche => 'proche:${defi.id}:${defi.prochainPalier?.seuil}:${defi.restantProchain}',
        _ => '${type.name}:${defi.id}',
      };

  @override
  String toString() => '$titre $texte';
}

String heure(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// « 1 000 F » : montant court pour les rappels (espaces insécables : le
/// montant ne se coupe pas en fin de ligne).
String montantCourt(int cfa) => Fcfa.formater(cfa).replaceAll(' FCFA', ' F').replaceAll(' ', '\u00A0');

/// Phrase de rappel vers le prochain gain (palier ou objectif) :
/// « Encore 3 SHAWARMA avant 20:00 pour gagner 1 000 F ».
String phraseRestant(Defi d) {
  final p = d.prochainPalier;
  return 'Encore ${d.restantProchain} ${d.nomProduits} avant ${heure(d.fin)} '
      'pour gagner ${montantCourt(p?.bonusCfa ?? d.bonusCfa)}';
}

/// Décide quels rappels montrer, une seule fois chacun et par jour.
/// Mémorisé sur l'appareil, par employée (les jours passés sont effacés).
class AnnoncesDefis {
  AnnoncesDefis(this._prefs);

  final SharedPreferences _prefs;

  static const _prefixe = 'defis_annonces_';

  /// Seuil « plus que N » : rappel à 3, 2 et 1 ventes restantes.
  static const seuilProche = 3;

  /// Dernières minutes : rappel quand il reste 15 minutes ou moins.
  static const dernieresMinutes = Duration(minutes: 15);

  Future<List<AnnonceDefi>> aAfficher(MesDefis defis, {required String employeId, required DateTime maintenant}) async {
    if (!defis.eligible) return const [];
    final date = '${maintenant.year}-${maintenant.month.toString().padLeft(2, '0')}-${maintenant.day.toString().padLeft(2, '0')}';
    final cle = '$_prefixe${employeId}_$date';
    _purger(cle);
    final deja = (_prefs.getStringList(cle) ?? const <String>[]).toSet();
    final annonces = calculer(defis, maintenant: maintenant, deja: deja);
    if (annonces.isNotEmpty) {
      await _prefs.setStringList(cle, [...deja, for (final a in annonces) a.cle]);
    }
    return annonces;
  }

  void _purger(String cleDuJour) {
    for (final k in _prefs.getKeys().where((k) => k.startsWith(_prefixe) && k != cleDuJour).toList()) {
      _prefs.remove(k);
    }
  }

  /// Règle pure (testée) : rappels dus maintenant, hors ceux déjà montrés.
  /// Un seul rappel par défi à la fois, le plus important.
  static List<AnnonceDefi> calculer(MesDefis defis, {required DateTime maintenant, Set<String> deja = const {}}) {
    final r = <AnnonceDefi>[];
    for (final d in defis.chemin) {
      final etat = d.etat(maintenant);
      AnnonceDefi? a;
      if (etat == EtatDefi.pris) {
        a = AnnonceDefi(TypeAnnonceDefi.pris, d, 'Défi gagné par ${d.gagnante}',
            '${d.nomProduits} : ${d.gagnante} a été la plus rapide. Le prochain défi est pour vous !');
      } else if (etat == EtatDefi.enCours) {
        final reste = d.fin.difference(maintenant);
        if (d.prochainPalier != null && d.restantProchain <= seuilProche && d.vendus > 0) {
          a = AnnonceDefi(TypeAnnonceDefi.proche, d,
              d.restantProchain == 1 ? 'Plus qu\'une vente !' : 'Plus que ${d.restantProchain} ventes !',
              phraseRestant(d));
        } else if (reste <= dernieresMinutes) {
          a = AnnonceDefi(TypeAnnonceDefi.dernieresMinutes, d, 'Dernières minutes !',
              '${phraseRestant(d)}. Proposez-le à chaque table.');
        } else {
          a = AnnonceDefi(TypeAnnonceDefi.nouveau, d, 'Nouveau défi : ${montantCourt(d.bonusTotalCfa)} à gagner',
              'Vendez ${d.quantite} ${d.nomProduits} avant ${heure(d.fin)}'
              '${d.mode == ModeDefi.premiere ? ', la première gagne' : ''}.');
        }
      }
      if (a == null || deja.contains(a.cle)) {
        // « nouveau » déjà vu mais rappel plus urgent possible : rien de plus ici.
        continue;
      }
      // Pas d'annonce « nouveau » pour un défi déjà proche ou en fin : la plus
      // urgente suffit ; et on ne réannonce pas « nouveau » après un rappel.
      if (a.type == TypeAnnonceDefi.nouveau &&
          deja.any((k) => k.endsWith(':${d.id}') || k.contains(':${d.id}:'))) {
        continue;
      }
      r.add(a);
    }
    return r;
  }
}

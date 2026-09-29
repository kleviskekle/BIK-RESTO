import 'package:shared_preferences/shared_preferences.dart';

/// Postes (activités) affichés par cette tablette, ex. : grill = Brochettes.
class PostesLocalDataSource {
  const PostesLocalDataSource(this._prefs);

  final SharedPreferences _prefs;

  static const _cle = 'kds.postes';

  Set<String> lire() => (_prefs.getStringList(_cle) ?? const []).toSet();

  Future<void> ecrire(Set<String> activites) => _prefs.setStringList(_cle, activites.toList());
}

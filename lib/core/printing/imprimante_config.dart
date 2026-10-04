import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../di/providers.dart';

// ── Clés SharedPreferences ───────────────────────────────────────────────────

const _cleNom = 'imprimante_thermique_nom';
const _cleUrl = 'imprimante_thermique_url';
const _cleAuto = 'impression_auto_active';
const _cleFormat = 'impression_format_mm';
String _cleImprimes(String date) => 'imprimes_$date';

// ── Imprimante sélectionnée ──────────────────────────────────────────────────

/// Imprimante thermique configurée pour l'impression automatique centralisée.
///
/// Persiste le nom et l'URL dans SharedPreferences ; reconstruit le [Printer]
/// au démarrage sans refaire un listage complet.
final imprimanteProvider = StateNotifierProvider<ImprimanteNotifier, Printer?>(
  (ref) => ImprimanteNotifier(ref.read(sharedPreferencesProvider)),
);

class ImprimanteNotifier extends StateNotifier<Printer?> {
  ImprimanteNotifier(this._prefs) : super(null) {
    _charger();
  }

  final SharedPreferences _prefs;

  void _charger() {
    final nom = _prefs.getString(_cleNom);
    final url = _prefs.getString(_cleUrl);
    if (nom != null && url != null) {
      state = Printer(url: url, name: nom);
    }
  }

  Future<void> selectionner(Printer p) async {
    state = p;
    await _prefs.setString(_cleNom, p.name);
    await _prefs.setString(_cleUrl, p.url);
  }

  Future<void> effacer() async {
    state = null;
    await _prefs.remove(_cleNom);
    await _prefs.remove(_cleUrl);
  }
}

// ── Auto-impression activée ──────────────────────────────────────────────────

/// Active ou désactive l'impression automatique sur le poste Manager.
final autoImpressionProvider = StateNotifierProvider<_BoolNotifier, bool>(
  (ref) => _BoolNotifier(ref.read(sharedPreferencesProvider), _cleAuto, defaut: true),
);

// ── Format du papier (mm) ────────────────────────────────────────────────────

/// Largeur du papier thermique : 58 ou 80 mm. Défaut : 80 mm.
final formatPapierProvider = StateNotifierProvider<_IntNotifier, int>(
  (ref) => _IntNotifier(ref.read(sharedPreferencesProvider), _cleFormat, defaut: 80),
);

// ── Déduplication des impressions ────────────────────────────────────────────

/// Ensemble des IDs de commandes déjà imprimées AUJOURD'HUI.
///
/// Persist en SharedPreferences (clé par date) pour survivre aux redémarrages
/// et éviter les impressions en double après reconnexion ou crash.
final impressionHistoriqueProvider =
    StateNotifierProvider<ImpressionHistoriqueNotifier, Set<String>>(
  (ref) => ImpressionHistoriqueNotifier(ref.read(sharedPreferencesProvider)),
);

class ImpressionHistoriqueNotifier extends StateNotifier<Set<String>> {
  ImpressionHistoriqueNotifier(this._prefs) : super({}) {
    _charger();
  }

  final SharedPreferences _prefs;

  void _charger() {
    final aujourd = _dateAujourd();
    final brut = _prefs.getString(_cleImprimes(aujourd)) ?? '';
    state = brut.isEmpty ? {} : brut.split(',').toSet();
  }

  bool estImprime(String commandeId) => state.contains(commandeId);

  Future<void> marquerImprime(String commandeId) async {
    if (state.contains(commandeId)) return;
    final nouveau = {...state, commandeId};
    state = nouveau;
    await _prefs.setString(_cleImprimes(_dateAujourd()), nouveau.join(','));
  }

  static String _dateAujourd() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }
}

// ── Notifiers génériques ─────────────────────────────────────────────────────

class _BoolNotifier extends StateNotifier<bool> {
  _BoolNotifier(this._prefs, this._cle, {required bool defaut})
      : super(_prefs.getBool(_cle) ?? defaut);

  final SharedPreferences _prefs;
  final String _cle;

  Future<void> basculer() async {
    state = !state;
    await _prefs.setBool(_cle, state);
  }

  Future<void> definir(bool v) async {
    state = v;
    await _prefs.setBool(_cle, v);
  }
}

class _IntNotifier extends StateNotifier<int> {
  _IntNotifier(this._prefs, this._cle, {required int defaut})
      : super(_prefs.getInt(_cle) ?? defaut);

  final SharedPreferences _prefs;
  final String _cle;

  Future<void> definir(int v) async {
    state = v;
    await _prefs.setInt(_cle, v);
  }
}

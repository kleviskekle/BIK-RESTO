import 'package:supabase_flutter/supabase_flutter.dart';

/// Accès brut à Supabase (Auth + fonctions RPC des migrations 001 et 017).
class AuthRemoteDataSource {
  const AuthRemoteDataSource(this._client);

  final SupabaseClient _client;

  Future<void> assurerSessionAnonyme() async {
    if (_client.auth.currentSession != null) return;
    await _client.auth.signInAnonymously();
  }

  /// Retourne `{succes: bool, employe?: {..., restaurant: {id, nom}}, erreur?: String, ...}`.
  Future<Map<String, dynamic>> connexionTelephone({required String telephone, required String pin}) async {
    final resultat = await _client.rpc(
      'connexion_telephone',
      params: {'p_telephone': telephone, 'p_code_pin': pin},
    );
    return Map<String, dynamic>.from(resultat as Map);
  }

  Future<Map<String, dynamic>?> employeCourant() async {
    final resultat = await _client.rpc('employe_courant');
    return resultat == null ? null : Map<String, dynamic>.from(resultat as Map);
  }

  Future<void> deconnexionEmploye() => _client.rpc('deconnexion_employe');
}

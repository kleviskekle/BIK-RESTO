import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/executer_requete.dart';
import '../../../core/realtime/temps_reel_commandes.dart';
import '../../../shared/domain/evenement_temps_reel.dart';
import '../../auth/domain/entities/role_employe.dart';
import '../domain/appels.dart';

/// Appels aux fonctions RPC de la migration 025.
class AppelsRepositoryImpl implements AppelsRepository {
  const AppelsRepositoryImpl(this._client);

  final SupabaseClient _client;

  static List<Map<String, dynamic>> _liste(Object? v) =>
      (v as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();

  static DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

  static Appel _appel(Map<String, dynamic> j, {required bool recu}) => Appel(
        id: j['id'] as String,
        message: j['message'] as String? ?? '',
        creeLe: _date(j['cree_le'])!,
        vuLe: _date(j['vu_le']),
        correspondantId: (recu ? j['de_id'] : j['vers_id']) as String,
        correspondantNom: (recu ? j['de_nom'] : j['vers_nom']) as String? ?? 'Inconnu',
        correspondantRole: RoleEmploye.depuisBase((recu ? j['de_role'] : j['vers_role']) as String?),
      );

  @override
  Future<List<MembreAppel>> annuaire() => executerRequete(() async => [
        for (final m in _liste(await _client.rpc('annuaire_appels')))
          MembreAppel(
            id: m['id'] as String,
            nom: m['nom'] as String? ?? 'Sans nom',
            role: RoleEmploye.depuisBase(m['role'] as String?),
            poste: m['poste'] as String?,
            enService: m['en_service'] as bool? ?? false,
          ),
      ]);

  @override
  Future<void> envoyer(String destinataireId, String message) => executerRequete(
      () => _client.rpc('envoyer_appel', params: {'p_vers': destinataireId, 'p_message': message}));

  @override
  Future<MesAppels> mesAppels() => executerRequete(() async {
        final j = Map<String, dynamic>.from(await _client.rpc('mes_appels') as Map);
        return MesAppels(
          recus: [for (final a in _liste(j['recus'])) _appel(a, recu: true)],
          envoyes: [for (final a in _liste(j['envoyes'])) _appel(a, recu: false)],
        );
      });

  @override
  Future<void> accuser(String appelId) =>
      executerRequete(() => _client.rpc('accuser_appel', params: {'p_id': appelId}));

  @override
  Stream<EvenementTempsReel> suivre(String restaurantId) =>
      suivreTableEtablissement(_client, restaurantId, table: 'appels', nomCanal: 'appels');
}

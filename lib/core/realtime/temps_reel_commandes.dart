import 'dart:async';
import 'dart:math' as math;

import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Signale chaque création / modification de `commandes` d'un établissement.
Stream<EvenementTempsReel> suivreCommandesEtablissement(SupabaseClient client, String restaurantId) =>
    suivreTableEtablissement(client, restaurantId, table: 'commandes');

/// Temps réel économe (migration 028, « Broadcast from Database ») : un
/// déclencheur diffuse sur le canal privé `bik:<restaurant>:<table>` un message
/// minimal — `{id, op, champs}` : identifiant, opération et **noms** des
/// champs modifiés, sans aucune valeur. L'appareil relit ensuite les données
/// par RPC (sécurisées). L'accès au canal est contrôlé par la RLS de
/// `realtime.messages` (membres de l'établissement uniquement).
///
/// Un même canal est partagé par tous les écrans abonnés (Supabase ferme un
/// canal ouvert deux fois sur le même sujet).
Stream<EvenementTempsReel> suivreTableEtablissement(
  SupabaseClient client,
  String restaurantId, {
  required String table,
}) =>
    _CanalPartage.pour(client, 'bik:$restaurantId:$table').flux();

class _CanalPartage {
  _CanalPartage._(this._client, this._sujet);

  static final _ouverts = <(SupabaseClient, String), _CanalPartage>{};

  static _CanalPartage pour(SupabaseClient client, String sujet) =>
      _ouverts.putIfAbsent((client, sujet), () => _CanalPartage._(client, sujet));

  final SupabaseClient _client;
  final String _sujet;
  final _abonnes = <StreamController<EvenementTempsReel>>{};
  RealtimeChannel? _canal;
  EvenementTempsReel? _dernierStatut;

  // Reconnexion automatique : délais en secondes (2 s, 5 s, 10 s, 30 s, 60 s).
  Timer? _timerReconnexion;
  int _tentatives = 0;
  static const _delais = [2, 5, 10, 30, 60];

  void _diffuser(EvenementTempsReel e) {
    if (e != EvenementTempsReel.changement) _dernierStatut = e;
    for (final a in [..._abonnes]) {
      if (!a.isClosed) a.add(e);
    }
  }

  void _onStatut(RealtimeSubscribeStatus statut, Object? _) {
    if (statut == RealtimeSubscribeStatus.subscribed) {
      _tentatives = 0;
      _timerReconnexion?.cancel();
      _timerReconnexion = null;
      _diffuser(EvenementTempsReel.connecte);
    } else {
      _diffuser(EvenementTempsReel.deconnecte);
      if (_abonnes.isNotEmpty) _planifierReconnexion();
    }
  }

  void _planifierReconnexion() {
    _timerReconnexion?.cancel();
    final delai = _delais[math.min(_tentatives, _delais.length - 1)];
    _tentatives++;
    _timerReconnexion = Timer(Duration(seconds: delai), _reconnecter);
  }

  void _reconnecter() {
    if (_abonnes.isEmpty) return;
    final ancien = _canal;
    // Crée le nouveau canal synchroniquement avant de supprimer l'ancien,
    // pour éviter toute fenêtre où _canal == null.
    _canal = _client
        .channel(_sujet, opts: const RealtimeChannelConfig(private: true))
        .onBroadcast(event: 'changement', callback: (_) => _diffuser(EvenementTempsReel.changement))
        .subscribe(_onStatut);
    if (ancien != null) _client.removeChannel(ancien).ignore();
  }

  Stream<EvenementTempsReel> flux() {
    late final StreamController<EvenementTempsReel> abonne;
    abonne = StreamController<EvenementTempsReel>(
      onListen: () {
        _abonnes.add(abonne);
        final statut = _dernierStatut;
        if (statut != null) abonne.add(statut);
        _canal ??= _client
            .channel(_sujet, opts: const RealtimeChannelConfig(private: true))
            .onBroadcast(event: 'changement', callback: (_) => _diffuser(EvenementTempsReel.changement))
            .subscribe(_onStatut);
      },
      onCancel: () async {
        _abonnes.remove(abonne);
        await abonne.close();
        if (_abonnes.isEmpty) {
          _timerReconnexion?.cancel();
          _timerReconnexion = null;
          _tentatives = 0;
          final c = _canal;
          _canal = null;
          _dernierStatut = null;
          _ouverts.remove((_client, _sujet));
          if (c != null) await _client.removeChannel(c);
        }
      },
    );
    return abonne.stream;
  }
}

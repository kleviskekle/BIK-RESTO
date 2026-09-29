import 'dart:async';

import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Signale chaque INSERT / UPDATE sur `commandes` d'un établissement.
/// La RLS (policy commandes_lecture_equipe) filtre ce que reçoit l'appareil.
/// [nomCanal] doit être unique par écran abonné.
Stream<EvenementTempsReel> suivreCommandesEtablissement(
  SupabaseClient client,
  String restaurantId, {
  required String nomCanal,
}) =>
    suivreTableEtablissement(client, restaurantId, table: 'commandes', nomCanal: nomCanal);

/// Même principe pour n'importe quelle table publiée ayant `restaurant_id`
/// (ex. `appels`). La RLS de la table filtre ce que reçoit l'appareil.
Stream<EvenementTempsReel> suivreTableEtablissement(
  SupabaseClient client,
  String restaurantId, {
  required String table,
  required String nomCanal,
}) {
  late final StreamController<EvenementTempsReel> flux;
  RealtimeChannel? canal;

  void emettre(EvenementTempsReel e) {
    if (!flux.isClosed) flux.add(e);
  }

  flux = StreamController<EvenementTempsReel>(
    onListen: () {
      canal = client
          .channel('$nomCanal-$restaurantId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: table,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: restaurantId,
            ),
            callback: (_) => emettre(EvenementTempsReel.changement),
          )
          .subscribe((statut, _) => emettre(statut == RealtimeSubscribeStatus.subscribed
              ? EvenementTempsReel.connecte
              : EvenementTempsReel.deconnecte));
    },
    onCancel: () async {
      final c = canal;
      if (c != null) await client.removeChannel(c);
      await flux.close();
    },
  );
  return flux.stream;
}

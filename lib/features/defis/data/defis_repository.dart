import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/executer_requete.dart';
import '../domain/defi.dart';

/// Défis à bonus des serveuses (migration 092). [restaurantId] null =
/// établissement de l'employé connecté.
class DefisRepository {
  const DefisRepository(this._client);

  final SupabaseClient _client;

  Future<MesDefis> mesDefis() => executerRequete(() async {
        final r = await _client.rpc('mes_defis');
        return MesDefis.depuisJson(Map<String, dynamic>.from(r as Map), recuLe: DateTime.now());
      });

  /// « Collecter » un gain : le marque comme vu (l'argent est déjà crédité).
  Future<void> collecter(String defiId) =>
      executerRequete(() => _client.rpc('collecter_defi', params: {'p_defi_id': defiId}));

  Future<DefisEquipeJour> defisEquipe({DateTime? jour, String? restaurantId}) => executerRequete(() async {
        final r = await _client.rpc('defis_equipe', params: {
          'p_jour': jour == null ? null : _jourIso(jour),
          'p_restaurant_id': restaurantId,
        });
        return DefisEquipeJour.depuisJson(Map<String, dynamic>.from(r as Map), recuLe: DateTime.now());
      });

  Future<void> creer(NouveauDefi d, {String? restaurantId}) => executerRequete(
        () => _client.rpc('creer_defi', params: {
          'p_produit_ids': d.produitIds,
          'p_quantite': d.quantite,
          'p_jour': _jourIso(d.jour),
          'p_heure_debut': d.heureDebut,
          'p_heure_fin': d.heureFin,
          'p_bonus_cfa': d.bonusCfa,
          'p_mode': d.mode.name,
          'p_utilisateur_id': d.utilisateurId,
          'p_titre': d.titre.trim(),
          'p_restaurant_id': restaurantId,
          'p_paliers': [for (final p in d.paliers) p.versJson()],
          // Envoyé seulement si oui : un défi d'un jour marche aussi sans la migration 098.
          if (d.chaqueJour) 'p_chaque_jour': true,
        }),
      );

  Future<void> arreter(String defiId, {String? restaurantId}) => executerRequete(
        () => _client.rpc('arreter_defi', params: {'p_defi_id': defiId, 'p_restaurant_id': restaurantId}),
      );

  /// Défi permanent (migration 098) : [action] = pause, reprendre ou supprimer.
  Future<void> gererQuotidien(String id, String action, {String? restaurantId}) => executerRequete(
        () => _client.rpc('gerer_defi_quotidien', params: {
          'p_id': id,
          'p_action': action,
          'p_restaurant_id': restaurantId,
        }),
      );

  static String _jourIso(DateTime j) =>
      '${j.year.toString().padLeft(4, '0')}-${j.month.toString().padLeft(2, '0')}-${j.day.toString().padLeft(2, '0')}';
}

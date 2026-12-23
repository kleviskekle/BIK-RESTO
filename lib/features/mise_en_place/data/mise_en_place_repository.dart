import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/executer_requete.dart';
import '../domain/mise_en_place.dart';

/// Mise en place shawarma (migration 094). [restaurantId] null =
/// établissement de l'employé connecté.
class MiseEnPlaceRepository {
  const MiseEnPlaceRepository(this._client);

  final SupabaseClient _client;

  EtatMiseEnPlace _etat(Object? r) => EtatMiseEnPlace.depuisJson(Map<String, dynamic>.from(r as Map));

  Future<EtatMiseEnPlace> etat({String? restaurantId}) => executerRequete(() async =>
      _etat(await _client.rpc('mep_etat', params: {'p_restaurant_id': restaurantId})));

  /// La cuisine lance un lot de [quantite]. Renvoie le nouvel état.
  Future<EtatMiseEnPlace> lancer(String preparationId, int quantite, {String? restaurantId}) =>
      executerRequete(() async => _etat(await _client.rpc('mep_lancer', params: {
            'p_preparation_id': preparationId,
            'p_quantite': quantite,
            'p_restaurant_id': restaurantId,
          })));

  /// [nombre] préparés trop anciens jetés.
  Future<EtatMiseEnPlace> retirer(String preparationId, int nombre, {String? restaurantId}) =>
      executerRequete(() async => _etat(await _client.rpc('mep_retirer', params: {
            'p_preparation_id': preparationId,
            'p_nombre': nombre,
            'p_restaurant_id': restaurantId,
          })));

  /// Corrige le nombre réellement préparé dans le lot en cours.
  Future<EtatMiseEnPlace> corriger(String preparationId, int quantite, {String? restaurantId}) =>
      executerRequete(() async => _etat(await _client.rpc('mep_corriger', params: {
            'p_preparation_id': preparationId,
            'p_quantite': quantite,
            'p_restaurant_id': restaurantId,
          })));

  Future<ConfigMiseEnPlace> config({String? restaurantId}) => executerRequete(() async {
        final r = await _client.rpc('mep_config', params: {'p_restaurant_id': restaurantId});
        return ConfigMiseEnPlace.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  Future<void> enregistrer(PreparationConfig p, {String? restaurantId}) => executerRequete(
        () => _client.rpc('mep_enregistrer', params: {
          'p_id': p.id,
          'p_nom': p.nom.trim(),
          'p_actif': p.actif,
          'p_parametres': p.parametresJson(),
          'p_produits': [for (final x in p.produits) x.versJson()],
          'p_restaurant_id': restaurantId,
        }),
      );

  Future<void> supprimer(String id, {String? restaurantId}) => executerRequete(
        () => _client.rpc('mep_supprimer', params: {'p_id': id, 'p_restaurant_id': restaurantId}),
      );
}

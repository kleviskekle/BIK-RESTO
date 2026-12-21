import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/executer_requete.dart';
import '../domain/stock_cuisine.dart';

/// Contrôle des stocks cuisine (migration 090). [restaurantId] null =
/// établissement de l'employé connecté.
class StockCuisineRepository {
  const StockCuisineRepository(this._client);

  final SupabaseClient _client;

  Future<EtatStockCuisine> etat({String? restaurantId}) => executerRequete(() async {
        final r = await _client.rpc('stock_cuisine_etat', params: {'p_restaurant_id': restaurantId});
        return EtatStockCuisine.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  /// Relevé par ingrédient : quantité restante (int) ou niveau ([NiveauStock]).
  /// Renvoie le nouvel état.
  Future<EtatStockCuisine> declarer(Map<String, Object> releves, {String? restaurantId}) =>
      executerRequete(() async {
        final r = await _client.rpc('stock_cuisine_declarer', params: {
          'p_releves': [
            for (final e in releves.entries)
              switch (e.value) {
                final NiveauStock n => {'ingredient_id': e.key, 'niveau': n.code},
                final v => {'ingredient_id': e.key, 'portions': v},
              },
          ],
          'p_restaurant_id': restaurantId,
        });
        return EtatStockCuisine.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  Future<ConfigStockCuisine> config({String? restaurantId}) => executerRequete(() async {
        final r = await _client.rpc('stock_cuisine_config', params: {'p_restaurant_id': restaurantId});
        return ConfigStockCuisine.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  Future<void> enregistrerIngredient(IngredientConfig i, {String? restaurantId}) => executerRequete(
        () => _client.rpc('stock_cuisine_enregistrer_ingredient', params: {
          'p_id': i.id,
          'p_nom': i.nom.trim(),
          'p_unite': i.unite.trim(),
          'p_actif': i.actif,
          'p_produits': [for (final p in i.produits) p.versJson()],
          'p_restaurant_id': restaurantId,
          'p_mode': i.mode.name,
        }),
      );

  Future<void> supprimerIngredient(String id, {String? restaurantId}) => executerRequete(
        () => _client.rpc('stock_cuisine_supprimer_ingredient', params: {
          'p_id': id,
          'p_restaurant_id': restaurantId,
        }),
      );

  Future<void> enregistrerParametres(ParametresStock p, {String? restaurantId}) => executerRequete(
        () => _client.rpc('stock_cuisine_enregistrer_parametres', params: {
          'p_heures': p.heures,
          'p_rappel_apres_portions': p.rappelApresPortions,
          'p_seuil_bas': p.seuilBas,
          'p_fin_service': p.finService,
          'p_restaurant_id': restaurantId,
        }),
      );
}

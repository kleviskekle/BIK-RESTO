import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/pilotage_suggestions.dart';

/// Pilotage manager des ventes suggérées (migration 079) : tableau de bord,
/// A/B test, réglages et boosts temporaires de commission.
class PilotageSuggestionsRepository {
  const PilotageSuggestionsRepository(this._client);

  final SupabaseClient _client;

  Future<TableauVentesSuggerees> tableau({required DateTime debut, required DateTime fin}) =>
      executerRequete(() async {
        final r = await _client.rpc('tableau_ventes_suggerees', params: {
          'p_debut': debut.toUtc().toIso8601String(),
          'p_fin': fin.toUtc().toIso8601String(),
        });
        return TableauVentesSuggerees.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  Future<ParametresSuggestion> parametres() => executerRequete(() async {
        final r = await _client.rpc('lire_parametres_suggestion');
        return ParametresSuggestion.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  Future<void> enregistrerParametres(ParametresSuggestion p) => executerRequete(
      () => _client.rpc('enregistrer_parametres_suggestion', params: {'p': p.versJson()}));

  Future<List<BoostSuggestion>> boosts() => executerRequete(() async {
        final r = await _client.rpc('lister_boosts_suggestion');
        return ((r as List?) ?? const [])
            .map((e) => BoostSuggestion.depuisJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      });

  Future<void> creerBoost({
    required String produitId,
    required String motif,
    required double bonusPercent,
    required int bonusCfa,
    required int dureeHeures,
  }) =>
      executerRequete(() => _client.rpc('enregistrer_boost_suggestion', params: {
            'p_produit_id': produitId,
            'p_motif': motif,
            'p_bonus_percent': bonusPercent,
            'p_bonus_cfa': bonusCfa,
            'p_duree_heures': dureeHeures,
          }));

  Future<void> arreterBoost(String id) =>
      executerRequete(() => _client.rpc('arreter_boost_suggestion', params: {'p_id': id}));
}

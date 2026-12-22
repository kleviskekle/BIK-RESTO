import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/pourboires_equipe.dart';

/// Pilotage manager du portefeuille « Pourboire » des serveuses (migration 081).
class PourboiresEquipeRepository {
  const PourboiresEquipeRepository(this._client);

  final SupabaseClient _client;

  Future<PourboiresEquipe> lire() => executerRequete(() async {
        final r = await _client.rpc('pourboires_equipe');
        return PourboiresEquipe.depuisJson(Map<String, dynamic>.from(r as Map));
      });

  /// Pourboires déjà remis, du plus récent au plus ancien (migration 088).
  /// [utilisateurId] null = toutes les serveuses.
  Future<List<RemisePourboire>> remises({String? utilisateurId, int limite = 100}) =>
      executerRequete(() async {
        final r = await _client.rpc('remises_pourboire', params: {
          'p_utilisateur_id': utilisateurId,
          'p_limite': limite,
        });
        return ((r as List?) ?? const [])
            .map((e) => RemisePourboire.depuisJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      });

  Future<void> enregistrerMontant(int montant) => executerRequete(
      () => _client.rpc('enregistrer_montant_pourboire', params: {'p_montant': montant}));

  /// Montant de base, palier du jour (seuil, 0 = sans palier, et montant
  /// au-delà) et palier par prix (seuil de prix, 0 = sans, et montant).
  Future<void> enregistrerParametres({
    required int montant,
    required int palier,
    required int montantAuDela,
    required int seuilPrix,
    required int montantProduitCher,
    required int palierVentes,
  }) =>
      executerRequete(() => _client.rpc('enregistrer_parametres_pourboire', params: {
            'p_montant': montant,
            'p_palier': palier,
            'p_montant_au_dela': montantAuDela,
            'p_seuil_prix': seuilPrix,
            'p_montant_produit_cher': montantProduitCher,
            'p_palier_ventes': palierVentes,
          }));

  /// Réglages de la part bière (migration 091), mêmes règles que la part
  /// restaurant.
  Future<void> enregistrerParametresBiere({
    required int montant,
    required int palier,
    required int montantAuDela,
    required int seuilPrix,
    required int montantProduitCher,
  }) =>
      executerRequete(() => _client.rpc('enregistrer_parametres_pourboire_biere', params: {
            'p_montant': montant,
            'p_palier': palier,
            'p_montant_au_dela': montantAuDela,
            'p_seuil_prix': seuilPrix,
            'p_montant_produit_cher': montantProduitCher,
          }));

  /// Range une catégorie du menu dans la part bière ([biere] vrai) ou
  /// restaurant (migration 091).
  Future<void> definirPartActivite({required String activiteId, required bool biere}) =>
      executerRequete(() => _client.rpc('definir_part_pourboire_activite', params: {
            'p_activite_id': activiteId,
            'p_part': biere ? 'biere' : 'restaurant',
          }));

  /// Marque [montant] comme remis à la serveuse ; renvoie son nouveau solde.
  Future<int> payer({required String utilisateurId, required int montant}) =>
      executerRequete(() async {
        final r = await _client.rpc('payer_pourboire', params: {
          'p_utilisateur_id': utilisateurId,
          'p_montant': montant,
        });
        return (r as num).round();
      });
}

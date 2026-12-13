import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/admin_entities.dart';
import '../../domain/repositories/admin_repository.dart';
import '../models/admin_models.dart';

/// Appels aux fonctions RPC de la migration 009.
class AdminRepositoryImpl implements AdminRepository {
  const AdminRepositoryImpl(this._client);

  final SupabaseClient _client;

  Future<Object?> _rpc(String nom, [Map<String, dynamic>? params]) async =>
      await _client.rpc(nom, params: params);

  Map<String, dynamic> _objet(Object? v) => Map<String, dynamic>.from(v as Map);

  List<Map<String, dynamic>> _liste(Object? v) => (v as List<dynamic>).cast<Map<String, dynamic>>();

  String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Future<List<Etablissement>> etablissements() => executerRequete(
      () async => _liste(await _rpc('admin_restaurants')).map(AdminModels.etablissement).toList());

  @override
  Future<Performance> performance(String? restaurantId, int jours) =>
      executerRequete(() async => AdminModels.performance(
          _objet(await _rpc('admin_performance', {'p_restaurant_id': restaurantId, 'p_jours': jours}))));

  @override
  Future<Performance> performancePlage(
    String? restaurantId,
    DateTime debut,
    DateTime fin, {
    DateTime? debutComp,
    DateTime? finComp,
  }) =>
      executerRequete(() async => AdminModels.performance(
          _objet(await _rpc('admin_performance_plage', {
            'p_restaurant_id': restaurantId,
            'p_debut': _date(debut),
            'p_fin': _date(fin),
            if (debutComp != null) 'p_debut_comp': _date(debutComp),
            if (finComp != null) 'p_fin_comp': _date(finComp),
          }))));

  @override
  Future<Previsions> previsions(String? restaurantId) => executerRequete(() async =>
      AdminModels.previsions(_objet(await _rpc('admin_previsions', {'p_restaurant_id': restaurantId}))));

  @override
  Future<List<Charge>> charges(String? restaurantId) =>
      executerRequete(() async => _liste(await _rpc('admin_charges', {'p_restaurant_id': restaurantId}))
          .map(AdminModels.charge)
          .toList());

  @override
  Future<void> enregistrerCharge(Charge c) => executerRequete(() => _rpc('admin_enregistrer_charge', {
        'p_id': c.id,
        'p_restaurant_id': c.restaurantId,
        'p_activite_id': c.activiteId,
        'p_categorie': c.categorie.code,
        'p_libelle': c.libelle,
        'p_montant': c.montant,
        'p_date_echeance': c.dateEcheance == null ? null : _date(c.dateEcheance!),
        'p_est_paye': c.estPaye,
      }));

  @override
  Future<void> payerCharge(String id) => executerRequete(() => _rpc('admin_payer_charge', {'p_id': id}));

  @override
  Future<void> supprimerCharge(String id) =>
      executerRequete(() => _rpc('admin_supprimer_charge', {'p_id': id}));

  @override
  Future<int> reconduireCharges(String? restaurantId) => executerRequete(() async =>
      (_objet(await _rpc('admin_reconduire_charges', {'p_restaurant_id': restaurantId}))['reconduites']
              as num)
          .toInt());

  @override
  Future<PlanEpargne> planEpargne(String? restaurantId, int taux) =>
      executerRequete(() async => AdminModels.plan(
          _objet(await _rpc('admin_plan_epargne', {'p_restaurant_id': restaurantId, 'p_taux': taux}))));

  @override
  Future<void> enregistrerEpargne(String restaurantId, int montant, String? motif) =>
      executerRequete(() => _rpc('admin_enregistrer_epargne', {
            'p_restaurant_id': restaurantId,
            'p_montant': montant,
            'p_motif': motif,
          }));

  @override
  Future<String> creerRestaurant(String nom, {String? telephone, String? adresse}) =>
      executerRequete(() async {
        final id = await _rpc('admin_creer_restaurant', {
          'p_nom': nom.trim(),
          if (telephone != null && telephone.trim().isNotEmpty) 'p_telephone': telephone.trim(),
          if (adresse != null && adresse.trim().isNotEmpty) 'p_adresse': adresse.trim(),
        });
        return id as String;
      });

  @override
  Future<void> archiverRestaurant(String id) =>
      executerRequete(() => _rpc('admin_archiver_restaurant', {'p_restaurant_id': id}));

  @override
  Future<void> restaurerRestaurant(String id) =>
      executerRequete(() => _rpc('admin_restaurer_restaurant', {'p_restaurant_id': id}));

  @override
  Future<void> supprimerRestaurant(String id) =>
      executerRequete(() => _rpc('admin_supprimer_restaurant', {'p_restaurant_id': id}));

  @override
  Future<Map<String, dynamic>> archiverCommandes({String? restaurantId, int jours = 2}) =>
      executerRequete(() async => _objet(await _rpc('admin_archiver_commandes', {
            if (restaurantId != null) 'p_restaurant_id': restaurantId,
            'p_jours': jours,
          })));

  @override
  Future<Map<String, dynamic>> supprimerHistorique(String restaurantId) =>
      executerRequete(() async =>
          _objet(await _rpc('admin_supprimer_historique', {'p_restaurant_id': restaurantId})));
}

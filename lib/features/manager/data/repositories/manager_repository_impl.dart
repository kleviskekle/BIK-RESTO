import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/realtime/temps_reel_commandes.dart';
import '../../domain/entities/achats_entities.dart';
import '../../domain/entities/alertes_entities.dart';
import '../../domain/entities/analyses.dart';
import '../../domain/entities/arrete_caisse.dart';
import '../../domain/entities/benefices_entities.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../../domain/entities/charges_fixes_entities.dart';
import '../../domain/entities/manager_entities.dart';
import '../../domain/entities/rapport_entities.dart';
import '../../domain/entities/suggestion_manager_entities.dart';
import '../../domain/entities/ventes_entities.dart';
import '../../domain/repositories/manager_repository.dart';
import '../models/manager_models.dart';

/// Appels aux fonctions RPC de la migration 004.
class ManagerRepositoryImpl implements ManagerRepository {
  const ManagerRepositoryImpl(this._client);

  final SupabaseClient _client;

  Future<Object?> _rpc(String nom, [Map<String, dynamic>? params]) async =>
      await _client.rpc(nom, params: params);

  Map<String, dynamic> _objet(Object? v) => Map<String, dynamic>.from(v as Map);

  List<Map<String, dynamic>> _liste(Object? v) => (v as List<dynamic>).cast<Map<String, dynamic>>();

  @override
  Future<TableauBord> tableauBord({String? restaurantId}) =>
      executerRequete(() async => ManagerModels.tableauBord(_objet(await _rpc(
          'tableau_bord_jour', restaurantId != null ? {'p_restaurant_id': restaurantId} : {}))));

  @override
  Future<List<CommandeManager>> commandes() => executerRequete(
      () async => _liste(await _rpc('commandes_manager')).map(ManagerModels.commande).toList());

  @override
  Future<void> encaisser(String commandeId, ModePaiement mode) => executerRequete(
      () => _rpc('encaisser_commande', {'p_commande_id': commandeId, 'p_mode_paiement': mode.code}));

  @override
  Future<void> annuler(String commandeId, String motif) =>
      executerRequete(() => _rpc('annuler_commande', {'p_commande_id': commandeId, 'p_motif': motif}));

  @override
  Future<void> modifier(String commandeId, Map<String, int> quantites) =>
      executerRequete(() => _rpc('modifier_commande', {
            'p_commande_id': commandeId,
            'p_lignes': [
              for (final e in quantites.entries)
                if (e.value > 0) {'produit_id': e.key, 'quantite': e.value},
            ],
          }));

  @override
  Future<List<SessionCaisse>> sessionsCaisse() => executerRequete(
      () async => _liste(await _rpc('sessions_caisse_manager')).map(ManagerModels.session).toList());

  @override
  Future<ResultatCloture> cloturer(String sessionId, int montantReel) =>
      executerRequete(() async => ManagerModels.cloture(_objet(await _rpc(
          'cloturer_session_caisse', {'p_session_id': sessionId, 'p_montant_reel': montantReel}))));

  @override
  Future<List<ActiviteCatalogue>> catalogue() => executerRequete(
      () async => _liste(await _rpc('catalogue_manager')).map(ManagerModels.activite).toList());

  @override
  Future<String> enregistrerActivite(FicheActivite f) => executerRequete(() async {
        final id = await _rpc('enregistrer_activite', {
          'p_id': f.id,
          'p_nom': f.nom,
          'p_poste': f.poste,
          'p_visible_service': f.visibleService,
          'p_icone': f.icone,
          'p_couleur': f.couleur,
        });
        return id as String;
      });

  @override
  Future<void> supprimerActivite(String id) =>
      executerRequete(() => _rpc('supprimer_activite', {'p_id': id}));

  @override
  Future<void> enregistrerArticle(ArticleCatalogue a) => executerRequete(() => _rpc('enregistrer_produit', {
        'p_id': a.id,
        'p_activite_id': a.activiteId,
        'p_nom': a.nom,
        'p_prix': a.prix,
        'p_prix_achat': a.prixAchat,
        'p_en_vente': a.enVente,
        'p_suivi_stock': a.suiviStock,
        'p_stock': a.stock,
        // '' retire l'image (le serveur la remet à null)
        'p_image_url': a.imageUrl ?? '',
        // null = inchangé ; '' retire le code (le serveur le remet à null)
        'p_code_barre': a.codeBarre,
      }));

  static const _typesImages = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'gif': 'image/gif',
  };

  @override
  Future<String> televerserImage(Uint8List octets, String extension) => executerRequete(() async {
        final ext = extension.toLowerCase().replaceAll('.', '');
        final type = _typesImages[ext];
        if (type == null) {
          throw const MetierFailure('Format d’image non pris en charge (JPG, PNG, WEBP, GIF).');
        }
        if (octets.length > 2 * 1024 * 1024) {
          throw const MetierFailure('Image trop lourde (2 Mo maximum).');
        }
        final chemin = 'articles/${const Uuid().v4()}.$ext';
        final stockage = _client.storage.from('produits');
        await stockage.uploadBinary(chemin, octets,
            fileOptions: FileOptions(contentType: type, upsert: true));
        return stockage.getPublicUrl(chemin);
      });

  @override
  Future<bool> supprimerArticle(String id) => executerRequete(() async {
        final r = _objet(await _rpc('supprimer_produit', {'p_id': id}));
        return r['resultat'] == 'archive';
      });

  @override
  Future<List<MembrePersonnel>> personnel() =>
      executerRequete(() async => _liste(await _rpc('utilisateurs_gestion')).map(ManagerModels.membre).toList());

  @override
  Future<void> enregistrerUtilisateur(FicheUtilisateur f) => executerRequete(() => _rpc('enregistrer_utilisateur', {
        'p_id': f.id,
        'p_prenom': f.prenom.trim(),
        'p_nom': f.nom.trim(),
        'p_role': f.role.code,
        'p_telephone': f.telephone,
        'p_code_pin': f.pin,
      }));

  @override
  Future<void> reinitialiserPin(String utilisateurId, String pin) =>
      executerRequete(() => _rpc('reinitialiser_pin', {'p_id': utilisateurId, 'p_code_pin': pin}));

  @override
  Future<void> definirActif(String utilisateurId, bool actif) =>
      executerRequete(() => _rpc('definir_actif_utilisateur', {'p_id': utilisateurId, 'p_actif': actif}));

  @override
  Future<BilanPoste> bilanPoste(String poste) =>
      executerRequete(() async => ManagerModels.bilan(_objet(await _rpc('bilan_poste', {'p_poste': poste}))));

  @override
  Future<List<SyntheseServeuse>> syntheseServeuses() => executerRequete(
      () async => _liste(await _rpc('synthese_serveuses')).map(ManagerModels.syntheseServeuse).toList());

  @override
  Future<ReactiviteService> reactivite() =>
      executerRequete(() async => ManagerModels.reactivite(_objet(await _rpc('reactivite_service'))));

  @override
  Future<ArreteEnCours> arreteEnCours() =>
      executerRequete(() async => ManagerModels.arreteEnCours(_objet(await _rpc('arrete_caisse_en_cours'))));

  @override
  Future<ArreteCaisse> cloturerArrete(Map<String, int> comptages) =>
      executerRequete(() async => ManagerModels.arrete(_objet(await _rpc('cloturer_arrete', {
            'p_comptages': [
              for (final e in comptages.entries) {'agent_id': e.key, 'reel': e.value},
            ],
          }))));

  @override
  Future<List<ArreteCaisse>> historiqueArretes() => executerRequete(
      () async => _liste(await _rpc('arretes_caisse_historique')).map(ManagerModels.arrete).toList());

  @override
  Future<Analyses> analyses(DateTime debut, DateTime fin) => executerRequete(() async => ManagerModels.analyses(
      _objet(await _rpc('analyses_periode', {
        'p_debut': debut.toUtc().toIso8601String(),
        'p_fin': fin.toUtc().toIso8601String(),
      }))));

  @override
  @override
  Future<DateTime> marquerImprimee(String commandeId) => executerRequete(() async {
        final v = await _rpc('marquer_commande_imprimee', {'p_commande_id': commandeId});
        return DateTime.parse(v as String).toLocal();
      });

  @override
  Stream<EvenementTempsReel> suivreChangements(String restaurantId) =>
      suivreCommandesEtablissement(_client, restaurantId);

  // --- Module Achats ---

  @override
  Future<List<CatalogueAchat>> cataloguesAchats() => executerRequete(
      () async => _liste(await _rpc('lister_catalogues_achats')).map(ManagerModels.catalogueAchat).toList());

  @override
  Future<List<CategorieAchat>> categoriesAchats() => executerRequete(
      () async => _liste(await _rpc('lister_categories_achats')).map(ManagerModels.categorieAchat).toList());

  @override
  Future<void> enregistrerAchat({
    required String categorieId,
    required int montant,
    String? note,
    required DateTime acheteLe,
  }) =>
      executerRequete(() => _rpc('enregistrer_achat', {
            'p_categorie_id': categorieId,
            'p_montant': montant,
            if (note != null && note.isNotEmpty) 'p_note': note,
            'p_achete_le': acheteLe.toUtc().toIso8601String(),
          }));

  @override
  Future<void> supprimerAchat(String id) =>
      executerRequete(() => _rpc('supprimer_achat', {'p_id': id}));

  @override
  Future<List<SuppressionAchat>> listeSuppressionsAchats() => executerRequete(
      () async => _liste(await _rpc('lister_suppressions_achats'))
          .map(ManagerModels.suppressionAchat)
          .toList());

  @override
  Future<List<Achat>> listerAchatsAnnee() => executerRequete(
      () async => _liste(await _rpc('lister_achats_annee')).map(ManagerModels.achat).toList());

  @override
  Future<CategorieAchat> enregistrerCategorieAchat({
    required String nom,
    required String emoji,
  }) =>
      executerRequete(() async {
        final id = await _rpc('enregistrer_categorie_achat', {
          'p_nom': nom.trim(),
          'p_emoji': emoji.trim().isEmpty ? '🛒' : emoji.trim(),
        });
        return CategorieAchat(
          id: id as String,
          nom: nom.trim(),
          emoji: emoji.trim().isEmpty ? '🛒' : emoji.trim(),
          predefinies: false,
        );
      });

  @override
  Future<void> modifierCategorieAchat({
    required String id,
    required String nom,
    required String emoji,
  }) =>
      executerRequete(() => _rpc('modifier_categorie_achat', {
            'p_id': id,
            'p_nom': nom.trim(),
            'p_emoji': emoji.trim(),
          }));

  @override
  Future<void> lierCategorieAuCatalogue({
    required String categorieId,
    String? catalogueId,
  }) =>
      executerRequete(() => _rpc('lier_categorie_achat_au_catalogue', {
            'p_categorie_id': categorieId,
            if (catalogueId != null) 'p_catalogue_id': catalogueId,
          }));

  @override
  Future<void> enregistrerCatalogueAchat({
    required String nom,
    required String emoji,
  }) =>
      executerRequete(() => _rpc('enregistrer_catalogue_achat', {
            'p_nom': nom.trim(),
            'p_emoji': emoji.trim().isEmpty ? '📦' : emoji.trim(),
          }));

  // --- Module Charges Fixes ---

  @override
  Future<StatsChargesFixes> statsChargesFixes() => executerRequete(
      () async => ManagerModels.statsChargesFixes(_objet(await _rpc('stats_charges_fixes'))));

  @override
  Future<void> enregistrerChargeFixe({
    String? id,
    required String libelle,
    required int montantMensuel,
    required int ordrePriorite,
  }) =>
      executerRequete(() => _rpc('enregistrer_charge_fixe', {
            'p_libelle': libelle,
            'p_montant_mensuel': montantMensuel,
            'p_ordre_priorite': ordrePriorite,
            if (id != null) 'p_id': id,
          }));

  @override
  Future<void> supprimerChargeFixe(String id) =>
      executerRequete(() => _rpc('supprimer_charge_fixe', {'p_id': id}));

  // --- Module Bénéfices & Marges ---

  @override
  Future<AnalyseBenefices> analyseBenefices(DateTime debut, DateTime fin) =>
      executerRequete(() async => ManagerModels.analyseBenefices(
            _objet(await _rpc('analyse_benefices', {
              'p_debut': debut.toUtc().toIso8601String(),
              'p_fin': fin.toUtc().toIso8601String(),
            })),
          ));

  @override
  Future<TotauxFinanciers> statsFinancieresPeriodes({String? restaurantId}) =>
      executerRequete(() async => ManagerModels.totauxFinanciers(
            _objet(await _rpc('stats_financieres_periodes',
                restaurantId != null ? {'p_restaurant_id': restaurantId} : {})),
          ));

  // --- Module Rapport ---

  @override
  Future<RapportMensuel> rapportMensuel(int annee, int mois, {String? restaurantId}) =>
      executerRequete(() async => ManagerModels.rapportMensuel(
            _objet(await _rpc('rapport_mensuel', {
              'p_annee': annee,
              'p_mois': mois,
              if (restaurantId != null) 'p_restaurant_id': restaurantId,
            })),
          ));

  @override
  Future<RapportPeriode> rapportPeriode(DateTime debut, DateTime fin, {String? restaurantId}) =>
      executerRequete(() async => ManagerModels.rapportPeriode(
            _objet(await _rpc('rapport_periode', {
              'p_debut': debut.toIso8601String().substring(0, 10),
              'p_fin':   fin.toIso8601String().substring(0, 10),
              if (restaurantId != null) 'p_restaurant_id': restaurantId,
            })),
          ));

  @override
  Future<List<PointTendance>> tendances30j({String? restaurantId}) =>
      executerRequete(() async {
        final raw = await _rpc('tendances_30j',
            restaurantId != null ? {'p_restaurant_id': restaurantId} : {});
        return _liste(raw).map(ManagerModels.pointTendance).toList();
      });

  // --- Multi-restaurant ---

  @override
  Future<List<Restaurant>> restaurantsAccessibles() => executerRequete(
      () async => _liste(await _rpc('mes_restaurants_accessibles')).map(ManagerModels.restaurant).toList());

  // --- Alertes automatiques ---

  @override
  Future<SeuilsAlertes> mesSeuils() =>
      executerRequete(() async => ManagerModels.seuilsAlertes(_objet(await _rpc('mes_seuils_alertes'))));

  @override
  Future<void> enregistrerSeuils(SeuilsAlertes seuils) => executerRequete(
      () => _rpc('enregistrer_seuils_alertes', {
            'p_seuil_achats': seuils.seuilAchatsMensuel,
            'p_alerte_solde': seuils.alerteSoldeNegatif,
          }));

  // --- Remise de caisse ---

  @override
  Future<void> validerRemiseCaisse(String commandeId) =>
      executerRequete(() => _rpc('valider_remise_caisse', {'p_commande_id': commandeId}));

  @override
  Future<void> refuserRemiseCaisse(String commandeId) =>
      executerRequete(() => _rpc('refuser_remise_caisse', {'p_commande_id': commandeId}));

  @override
  Future<List<RemiseCaisseManager>> listeRemisesCaisse() => executerRequete(
      () async => _liste(await _rpc('liste_remises_caisse')).map(ManagerModels.remise).toList());

  @override
  Future<List<PeriodeVentes>> ventesHistorique(String granularite, {int? annee}) =>
      executerRequete(() async => _liste(await _rpc('manager_ventes_historique', {
            'p_granularite': granularite,
            if (annee != null) 'p_annee': annee,
          })).map(ManagerModels.periodeVentes).toList());

  // --- Module Suggestions ---

  @override
  Future<List<SuggestionRegle>> listerSuggestionRegles() =>
      executerRequete(() async {
        final raw = await _rpc('lister_suggestion_regles');
        return (raw as List<dynamic>).cast<Map<String, dynamic>>().map(_regle).toList();
      });

  @override
  Future<String> enregistrerSuggestionRegle(FicheSuggestionRegle fiche) =>
      executerRequete(() async {
        final r = await _rpc('enregistrer_suggestion_regle', {
          'p_id':                       fiche.id,
          'p_produit_declencheur_id':   fiche.produitDeclencheurId,
          'p_activite_declencheur_id':  fiche.activiteDeclencheurId,
          'p_produit_suggere_id':       fiche.produitSuggereId,
          'p_libelle':                  fiche.libelle,
          'p_commission_percent':       fiche.commissionPercent,
          'p_commission_montant_cfa':   fiche.commissionMontantCfa,
          'p_priorite':                 fiche.priorite,
          'p_actif':                    fiche.actif,
        });
        return r as String;
      });

  @override
  Future<void> supprimerSuggestionRegle(String id) =>
      executerRequete(() => _rpc('supprimer_suggestion_regle', {'p_id': id}));

  @override
  Future<StatsSuggestions> statsSuggestions() =>
      executerRequete(() async => _statsMap(_objet(await _rpc('stats_suggestions_manager'))));

  @override
  Future<List<TopProduitSuggestion>> topProduitsSuggestions({String critere = 'conversion'}) =>
      executerRequete(() async {
        final lignes = await _client.rpc(
          'top_produits_suggestions',
          params: {'p_critere': critere},
        ) as List<dynamic>;
        return lignes.cast<Map<String, dynamic>>().map(_topProduit).toList();
      });

  static TopProduitSuggestion _topProduit(Map<String, dynamic> m) =>
      TopProduitSuggestion(
        produitId:               m['produit_id'] as String,
        nom:                     m['nom'] as String,
        activiteNom:             m['activite_nom'] as String,
        prix:                    (m['prix'] as num).toInt(),
        imageUrl:                m['image_url'] as String?,
        nbAffiches:              (m['nb_affiches'] as num).toInt(),
        nbAcceptes:              (m['nb_acceptes'] as num).toInt(),
        tauxConversionPercent:   (m['taux_conversion_percent'] as num).toInt(),
        commissionTotalCfa:      (m['commission_total_cfa'] as num).toInt(),
        commissionMoyCfa:        (m['commission_moy_cfa'] as num).toInt(),
        accroche:                (m['accroche'] as String?) ?? '',
      );

  static SuggestionRegle _regle(Map<String, dynamic> m) => SuggestionRegle(
        id:                       m['id'] as String,
        produitDeclencheurId:     m['produit_declencheur_id'] as String?,
        produitDeclencheurNom:    m['produit_declencheur_nom'] as String?,
        activiteDeclencheurId:    m['activite_declencheur_id'] as String?,
        activiteDeclencheurNom:   m['activite_declencheur_nom'] as String?,
        produitSuggereId:         m['produit_suggere_id'] as String,
        produitSuggereNom:        m['produit_suggere_nom'] as String,
        produitSuggerePrix:       (m['produit_suggere_prix'] as num).toInt(),
        libelle:                  (m['libelle'] as String?) ?? '',
        commissionPercent:        (m['commission_percent'] as num).toDouble(),
        commissionMontantCfa:     (m['commission_montant_cfa'] as num).toInt(),
        priorite:                 (m['priorite'] as num).toInt(),
        actif:                    m['actif'] as bool,
        creeLe:                   DateTime.parse(m['cree_le'] as String),
      );

  static StatsSuggestions _statsMap(Map<String, dynamic> m) => StatsSuggestions(
        nbSuggestions:            (m['nb_suggestions'] as num).toInt(),
        totalVentesCfa:           (m['total_ventes_cfa'] as num).toInt(),
        totalCommissionsCfa:      (m['total_commissions_cfa'] as num).toInt(),
        commissionsCrediteesCfa:  (m['commissions_creditees_cfa'] as num).toInt(),
        nbAffiches:               (m['nb_affiches'] as num? ?? 0).toInt(),
        tauxConversionPercent:    (m['taux_conversion_percent'] as num? ?? 0).toInt(),
        topPerformers: ((m['top_performers'] as List?) ?? [])
            .cast<Map<String, dynamic>>()
            .map((e) => PerformanceSuggestion(
                  employeId:      e['employe_id'] as String,
                  employeNom:     e['employe_nom'] as String,
                  nbVentes:       (e['nb_ventes'] as num).toInt(),
                  ventesCfa:      (e['ventes_cfa'] as num).toInt(),
                  commissionsCfa: (e['commissions_cfa'] as num).toInt(),
                ))
            .toList(),
      );
}

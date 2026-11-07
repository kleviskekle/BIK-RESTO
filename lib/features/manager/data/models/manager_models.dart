import 'package:resto_manager/features/auth/domain/entities/restaurant.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/remise_caisse_statut.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

import '../../../../core/utils/emojis_produits.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../domain/entities/achats_entities.dart';
import '../../domain/entities/alertes_entities.dart';
import '../../domain/entities/analyses.dart';
import '../../domain/entities/arrete_caisse.dart';
import '../../domain/entities/benefices_entities.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../../domain/entities/charges_fixes_entities.dart';
import '../../domain/entities/manager_entities.dart';
import '../../domain/entities/rapport_entities.dart';
import '../../domain/entities/ventes_entities.dart';

int _fcfa(Object? v) => (v as num? ?? 0).round();

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

List<Map<String, dynamic>> _liste(Object? v) =>
    (v as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();

abstract final class ManagerModels {
  static AgentCaisse agentCaisse(Map<String, dynamic> x) => AgentCaisse(
        agentId: x['agent_id'] as String?,
        nom: x['nom'] as String? ?? 'Inconnu',
        role: x['role'] as String?,
        nb: (x['nb'] as num? ?? 0).toInt(),
        especes: _fcfa(x['especes']),
        mobileMoney: _fcfa(x['mobile_money']),
        carte: _fcfa(x['carte']),
        total: _fcfa(x['total']),
        reel: x['reel'] == null ? null : _fcfa(x['reel']),
        ecart: x['ecart'] == null ? null : _fcfa(x['ecart']),
      );

  static ArreteCaisse arrete(Map<String, dynamic> x) => ArreteCaisse(
        id: x['id'] as String,
        debut: _date(x['debut'])!,
        fin: _date(x['fin'])!,
        cloturePar: x['cloture_par'] as String?,
        nbEncaissements: (x['nb_encaissements'] as num? ?? 0).toInt(),
        totalEncaisse: _fcfa(x['total_encaisse']),
        totalEspeces: _fcfa(x['total_especes']),
        totalMobileMoney: _fcfa(x['total_mobile_money']),
        totalCarte: _fcfa(x['total_carte']),
        totalReelEspeces: _fcfa(x['total_reel_especes']),
        ecartTotal: _fcfa(x['ecart_total']),
        nbNonEncaissees: (x['nb_non_encaissees'] as num? ?? 0).toInt(),
        montantNonEncaisse: _fcfa(x['montant_non_encaisse']),
        agents: [for (final a in _liste(x['agents'])) agentCaisse(a)],
      );

  static RemiseCaisseManager remise(Map<String, dynamic> j) => RemiseCaisseManager(
        id: j['id'] as String,
        commandeId: j['commande_id'] as String,
        numero: (j['numero'] as num?)?.toInt(),
        serveuseNom: j['serveuse_nom'] as String? ?? '—',
        montant: (j['montant'] as num? ?? 0).toInt(),
        modePaiement: j['mode_paiement'] as String?,
        statut: j['statut'] as String? ?? 'en_attente',
        createdAt: _date(j['created_at'])!,
        validatedAt: _date(j['validated_at']),
      );

  static ArreteEnCours arreteEnCours(Map<String, dynamic> x) => ArreteEnCours(
        debut: _date(x['debut'])!,
        fin: _date(x['fin'])!,
        agents: [for (final a in _liste(x['agents'])) agentCaisse(a)],
        nonEncaissees: [
          for (final n in _liste(x['non_encaissees']))
            NonEncaisse(
              nom: n['nom'] as String? ?? 'Inconnu',
              nb: (n['nb'] as num? ?? 0).toInt(),
              montant: _fcfa(n['montant']),
            ),
        ],
        dernier: x['dernier'] is Map ? arrete(Map<String, dynamic>.from(x['dernier'] as Map)) : null,
      );

  /// Résultat de la fonction SQL analyses_periode (migration 022).
  static Analyses analyses(Map<String, dynamic> j) {
    final r = Map<String, dynamic>.from(j['resume'] as Map? ?? const {});
    int n(Object? v) => (v as num? ?? 0).toInt();
    return Analyses(
      nbCommandes: n(r['nb_commandes']),
      ca: _fcfa(r['ca']),
      encaisse: _fcfa(r['encaisse']),
      nbAnnulees: n(r['nb_annulees']),
      montantAnnule: _fcfa(r['montant_annule']),
      produits: [
        for (final x in _liste(j['produits']))
          ProduitAnalyse(
            produit: x['produit'] as String? ?? '?',
            activite: x['activite'] as String? ?? '?',
            quantite: n(x['quantite']),
            ca: _fcfa(x['ca']),
          ),
      ],
      personnel: [
        for (final x in _liste(j['personnel']))
          MembreAnalyse(
            nom: x['nom'] as String? ?? 'Inconnu',
            role: x['role'] as String?,
            nbCommandes: n(x['nb_commandes']),
            ca: _fcfa(x['ca']),
          ),
      ],
      creneaux: [
        for (final x in _liste(j['creneaux']))
          CreneauAnalyse(debut: _date(x['debut'])!, nb: n(x['nb']), ca: _fcfa(x['ca'])),
      ],
      modes: [
        for (final x in _liste(j['modes']))
          ModeAnalyse(mode: x['mode'] as String? ?? 'inconnu', nb: n(x['nb']), montant: _fcfa(x['montant'])),
      ],
      annulations: [
        for (final x in _liste(j['annulations']))
          AnnulationAnalyse(
            numero: x['numero'] as int?,
            creeLe: _date(x['created_at'])!,
            annuleeLe: _date(x['annulee_le']),
            total: _fcfa(x['total']),
            motif: x['motif'] as String?,
            annuleePar: x['annulee_par'] as String?,
            emetteur: x['emetteur'] as String?,
          ),
      ],
      zones: [
        for (final x in _liste(j['zones']))
          ZoneAnalyse(
            zone: (x['zone'] as String? ?? '?') == 'A emporter' ? 'À emporter' : (x['zone'] as String? ?? '?'),
            nb: n(x['nb']),
            ca: _fcfa(x['ca']),
          ),
      ],
    );
  }

  static TableauBord tableauBord(Map<String, dynamic> j) {
    List<Ventilation> ventilation(String cle, String champ) => [
          for (final x in _liste(j[cle]))
            Ventilation(
              champ == 'mode'
                  ? (ModePaiement.depuisCode(x['mode'] as String?)?.libelle ?? 'Non précisé')
                  : (x[champ] as String? ?? '?'),
              _fcfa(x['montant']),
              x['nombre'] as int?,
            ),
        ];

    return TableauBord(
      caEncaisse: _fcfa(j['ca_encaisse']),
      nbEncaissees: j['nb_encaissees'] as int? ?? 0,
      nbCommandes: j['nb_commandes'] as int? ?? 0,
      nbEnCuisine: j['nb_en_cuisine'] as int? ?? 0,
      nbAnnulees: j['nb_annulees'] as int? ?? 0,
      montantAnnule: _fcfa(j['montant_annule']),
      nbAEncaisser: j['nb_a_encaisser'] as int? ?? 0,
      montantAEncaisser: _fcfa(j['montant_a_encaisser']),
      totalAchatsJour: _fcfa(j['total_achats_jour']),
      parActivite: ventilation('par_activite', 'activite'),
      parMode: ventilation('par_mode', 'mode'),
      parServeuse: ventilation('par_serveuse', 'serveuse'),
    );
  }

  static CommandeManager commande(Map<String, dynamic> j) => CommandeManager(
        id: j['id'] as String,
        numero: j['numero'] as int?,
        type: TypeCommande.depuisCode(j['type_commande'] as String?),
        numTable: j['num_table'] as String?,
        statut: StatutCommande.depuisCode(j['statut'] as String?),
        creeLe: _date(j['created_at'])!,
        total: _fcfa(j['total_cfa']),
        modePaiement: ModePaiement.depuisCode(j['mode_paiement'] as String?),
        encaisseLe: _date(j['encaisse_le']),
        motifAnnulation: j['motif_annulation'] as String?,
        serveuse: j['serveuse'] as String?,
        preteLe: _date(j['prete_le']),
        recupereeLe: _date(j['recuperee_le']),
        emetteurRole: j['emetteur_role'] as String?,
        imprimeLe: _date(j['imprime_le']),
        remiseCaisseStatut: RemiseCaisseStatut.depuisCode(j['remise_caisse_statut'] as String?),
        remiseCaisseLe: _date(j['remise_caisse_le']),
        lignes: [
          for (final l in _liste(j['lignes']))
            LigneManager(
              produitId: l['produit_id'] as String,
              produit: l['produit'] as String,
              quantite: l['quantite'] as int,
              prixUnitaire: _fcfa(l['prix_unitaire']),
              activite: l['activite'] as String?,
              poste: l['poste'] as String?,
            ),
        ],
      );

  static SessionCaisse session(Map<String, dynamic> j) => SessionCaisse(
        id: j['id'] as String,
        ouverte: j['statut'] == 'ouverte',
        serveuse: j['serveuse'] as String?,
        manager: j['manager'] as String?,
        ouverteLe: _date(j['heure_ouverture'])!,
        fermeeLe: _date(j['heure_fermeture']),
        nbCommandes: j['nb_commandes'] as int? ?? 0,
        totalVentes: _fcfa(j['total_ventes']),
        totalEncaisse: _fcfa(j['total_encaisse']),
        especes: _fcfa(j['especes']),
        carte: _fcfa(j['carte']),
        mobileMoney: _fcfa(j['mobile_money']),
        nbNonEncaissees: j['nb_non_encaissees'] as int? ?? 0,
        montantNonEncaisse: _fcfa(j['montant_non_encaisse']),
        totalTheorique: _fcfa(j['total_theorique']),
        totalReel: _fcfa(j['total_reel']),
        ecart: _fcfa(j['ecart']),
      );

  static ActiviteCatalogue activite(Map<String, dynamic> j) => ActiviteCatalogue(
        id: j['id'] as String,
        nom: j['nom'] as String,
        poste: j['poste'] as String? ?? 'cuisine',
        visibleService: j['visible_service'] as bool? ?? true,
        icone: j['icone'] as String? ?? '🍽️',
        couleur: j['couleur'] as String? ?? '#607D8B',
        articles: [
          for (final a in _liste(j['articles']))
            ArticleCatalogue(
              id: a['id'] as String,
              activiteId: j['id'] as String,
              nom: a['nom'] as String,
              prix: _fcfa(a['prix']),
              prixAchat: (a['prix_achat'] as num? ?? 0).toInt(),
              enVente: a['en_vente'] as bool? ?? true,
              suiviStock: a['suivi_stock'] as bool? ?? false,
              stock: (a['stock'] as num? ?? 0).toInt(),
              imageUrl: a['image_url'] as String?,
              codeBarre: a['code_barre'] as String?,
            ),
        ]..sort((x, y) => cleTriNom(x.nom).compareTo(cleTriNom(y.nom))), // émoji ignoré
      );

  static MembrePersonnel membre(Map<String, dynamic> j) => MembrePersonnel(
        id: j['id'] as String,
        nom: j['nom'] as String,
        role: RoleEmploye.depuisBase(j['role'] as String?),
        poste: j['poste'] as String?,
        actif: j['actif'] as bool? ?? true,
        enServiceDepuis: _date(j['en_service_depuis']),
        caisseOuverte: j['caisse_ouverte'] as bool? ?? false,
        prenom: (j['prenom'] as String?)?.trim() ?? '',
        nomFamille: (j['nom_famille'] as String?)?.trim() ?? '',
        telephone: j['telephone'] as String?,
        aPin: j['a_pin'] as bool? ?? true,
        modifiable: j['modifiable'] as bool? ?? false,
      );

  static BilanPoste bilan(Map<String, dynamic> j) => BilanPoste(
        activites: (j['activites'] as List<dynamic>? ?? const []).cast<String>(),
        caVendu: _fcfa(j['ca_vendu']),
        caEncaisse: _fcfa(j['ca_encaisse']),
        nbArticles: (j['nb_articles'] as num? ?? 0).toInt(),
        articles: [
          for (final a in _liste(j['articles']))
            ArticleBilan(
              produit: a['produit'] as String,
              quantite: (a['quantite'] as num? ?? 0).toInt(),
              montant: _fcfa(a['montant']),
              suiviStock: a['suivi_stock'] as bool? ?? false,
              stock: a['stock'] as int? ?? 0,
              enVente: a['en_vente'] as bool? ?? true,
            ),
        ],
      );

  static SyntheseServeuse syntheseServeuse(Map<String, dynamic> j) {
    int n(String cle) => (j[cle] as num? ?? 0).toInt();
    return SyntheseServeuse(
      serveuse: j['serveuse'] as String? ?? '?',
      nbCommandes: n('nb_commandes'),
      totalVentes: _fcfa(j['total_ventes']),
      encaisse: _fcfa(j['encaisse']),
      especes: _fcfa(j['especes']),
      aEncaisser: _fcfa(j['a_encaisser']),
      nbAEncaisser: n('nb_a_encaisser'),
      nbEnPreparation: n('nb_en_preparation'),
      nbPretes: n('nb_pretes'),
    );
  }

  static ReactiviteService reactivite(Map<String, dynamic> j) {
    Duration s(Object? v) => Duration(seconds: (v as num? ?? 0).toInt());
    return ReactiviteService(
      nbRecuperees: (j['nb_recuperees'] as num? ?? 0).toInt(),
      delaiMoyen: s(j['delai_moyen_s']),
      delaiMedian: s(j['delai_median_s']),
      delaiMax: s(j['delai_max_s']),
      parServeuse: [
        for (final x in _liste(j['par_serveuse']))
          (x['serveuse'] as String? ?? '?', (x['nb'] as num? ?? 0).toInt(), s(x['delai_moyen_s'])),
      ],
      enAttente: [
        for (final x in _liste(j['en_attente']))
          (x['numero'] as int?, x['serveuse'] as String?, s(x['depuis_s'])),
      ],
    );
  }

  static ResultatCloture cloture(Map<String, dynamic> j) => ResultatCloture(
        theorique: _fcfa(j['total_theorique']),
        reel: _fcfa(j['total_reel']),
        ecart: _fcfa(j['ecart']),
      );

  // --- Module Achats ---

  static CatalogueAchat catalogueAchat(Map<String, dynamic> j) => CatalogueAchat(
        id: j['id'] as String,
        nom: j['nom'] as String? ?? '?',
        emoji: j['emoji'] as String? ?? '📦',
        ordre: (j['ordre'] as num? ?? 99).toInt(),
      );

  static CategorieAchat categorieAchat(Map<String, dynamic> j) => CategorieAchat(
        id: j['id'] as String,
        nom: j['nom'] as String? ?? '?',
        emoji: j['emoji'] as String? ?? '🛒',
        predefinies: j['predefinies'] as bool? ?? false,
        catalogueId: j['catalogue_id'] as String?,
        catalogueNom: j['catalogue_nom'] as String?,
        catalogueEmoji: j['catalogue_emoji'] as String?,
      );

  static Achat achat(Map<String, dynamic> j) => Achat(
        id: j['id'] as String,
        nom: j['nom'] as String? ?? '?',
        emoji: j['emoji'] as String? ?? '🛒',
        categorieId: j['categorie_id'] as String? ?? '',
        montant: _fcfa(j['montant']),
        note: j['note'] as String?,
        acheteLe: _date(j['achete_le'])!,
        catalogueId: j['catalogue_id'] as String?,
        catalogueNom: j['catalogue_nom'] as String?,
        catalogueEmoji: j['catalogue_emoji'] as String?,
      );

  static SuppressionAchat suppressionAchat(Map<String, dynamic> j) =>
      SuppressionAchat(
        id: j['id'] as String,
        nom: j['nom'] as String? ?? '?',
        emoji: j['emoji'] as String? ?? '🛒',
        categorieNom: j['categorie_nom'] as String? ?? '?',
        catalogueNom: j['catalogue_nom'] as String?,
        catalogueEmoji: j['catalogue_emoji'] as String?,
        montant: _fcfa(j['montant']),
        note: j['note'] as String?,
        acheteLe: _date(j['achete_le'])!,
        supprimeLe: _date(j['supprime_le'])!,
        supprimeParNom: j['supprime_par_nom'] as String? ?? 'Inconnu',
      );

  // --- Module Charges Fixes ---

  static CouvertureCharge couvertureCharge(Map<String, dynamic> j) => CouvertureCharge(
        id: j['id'] as String,
        libelle: j['libelle'] as String? ?? '?',
        montantMensuel: _fcfa(j['montant_mensuel']),
        ordrePriorite: (j['ordre_priorite'] as num? ?? 99).toInt(),
        montantCouvert: _fcfa(j['montant_couvert']),
        montantRestant: _fcfa(j['montant_restant']),
        couverturePct: (j['couverture_pct'] as num? ?? 0).toInt(),
        joursRestants: j['jours_restants'] == null ? null : (j['jours_restants'] as num).toInt(),
      );

  // --- Module Bénéfices & Marges ---

  static BeneficeProduit beneficeProduit(Map<String, dynamic> j) => BeneficeProduit(
        produit:   j['produit']   as String? ?? '?',
        categorie: j['categorie'] as String? ?? '?',
        poste:     j['poste']     as String? ?? 'cuisine',
        quantite:  (j['quantite'] as num? ?? 0).toInt(),
        ca:        _fcfa(j['ca']),
        cout:      _fcfa(j['cout']),
        benefice:  _fcfa(j['benefice']),
        margePct:  (j['marge_pct'] as num? ?? 0).toInt(),
      );

  static BeneficeCategorie beneficeCategorie(Map<String, dynamic> j) => BeneficeCategorie(
        categorie:  j['categorie']  as String? ?? '?',
        poste:      j['poste']      as String? ?? 'cuisine',
        quantite:   (j['quantite']  as num? ?? 0).toInt(),
        ca:         _fcfa(j['ca']),
        cout:       _fcfa(j['cout']),
        benefice:   _fcfa(j['benefice']),
        margePct:   (j['marge_pct']  as num? ?? 0).toInt(),
        nbProduits: (j['nb_produits'] as num? ?? 0).toInt(),
      );

  static TotauxFinanciers totauxFinanciers(Map<String, dynamic> j) => TotauxFinanciers(
        beneficeJour:  _fcfa(j['benefice_jour']),
        beneficeMois:  _fcfa(j['benefice_mois']),
        beneficeAnnee: _fcfa(j['benefice_annee']),
        achatsJour:    _fcfa(j['achats_jour']),
        achatsMois:    _fcfa(j['achats_mois']),
        achatsAnnee:   _fcfa(j['achats_annee']),
        caJour:        _fcfa(j['ca_jour']),
        caMois:        _fcfa(j['ca_mois']),
        caAnnee:       _fcfa(j['ca_annee']),
      );

  static AnalyseBenefices analyseBenefices(Map<String, dynamic> j) {
    final r = Map<String, dynamic>.from(j['resume'] as Map? ?? const {});
    return AnalyseBenefices(
      resume: ResumeBenefices(
        caTotal:       _fcfa(r['ca_total']),
        coutTotal:     _fcfa(r['cout_total']),
        beneficeTotal: _fcfa(r['benefice_total']),
        margeMoyenne:  (r['marge_moyenne'] as num? ?? 0).toInt(),
      ),
      parProduit:   _liste(j['par_produit']).map(beneficeProduit).toList(),
      parCategorie: _liste(j['par_categorie']).map(beneficeCategorie).toList(),
    );
  }

  static StatsChargesFixes statsChargesFixes(Map<String, dynamic> j) => StatsChargesFixes(
        totalCharges: _fcfa(j['total_charges']),
        caMois: _fcfa(j['ca_mois']),
        joursEcoules: (j['jours_ecoules'] as num? ?? 1).toInt(),
        moyenneJour: _fcfa(j['moyenne_jour']),
        parCharge: [for (final x in _liste(j['par_charge'])) couvertureCharge(x)],
      );

  static RapportPeriode rapportPeriode(Map<String, dynamic> j) => RapportPeriode(
        debut:         DateTime.parse(j['debut'] as String),
        fin:           DateTime.parse(j['fin']   as String),
        restaurantNom: j['restaurant_nom'] as String? ?? '',
        ca:            _fcfa(j['ca']),
        nbCommandes:   (j['nb_commandes']  as num? ?? 0).toInt(),
        achatsTotal:   _fcfa(j['achats_total']),
        chargesFixes:  0,
        chargesDetail: const [],
        beneficeNet:   _fcfa(j['benefice_net']),
        solde:         _fcfa(j['solde']),
        achatParCategorie: [
          for (final x in _liste(j['achats_par_categorie']))
            AchatCategorieSomme(
              nom:     x['nom']   as String? ?? '',
              emoji:   x['emoji'] as String? ?? '🛒',
              montant: _fcfa(x['montant']),
            ),
        ],
      );

  static RapportMensuel rapportMensuel(Map<String, dynamic> j) => RapportMensuel(
        annee:           (j['annee']         as num).toInt(),
        mois:            (j['mois']          as num).toInt(),
        restaurantNom:   j['restaurant_nom'] as String? ?? '',
        ca:              _fcfa(j['ca']),
        nbCommandes:     (j['nb_commandes']  as num? ?? 0).toInt(),
        achatsTotal:     _fcfa(j['achats_total']),
        chargesFixes:    _fcfa(j['charges_fixes']),
        beneficeNet:     _fcfa(j['benefice_net']),
        solde:           _fcfa(j['solde']),
        achatParCategorie: [
          for (final x in _liste(j['achats_par_categorie']))
            AchatCategorieSomme(
              nom:     x['nom']    as String? ?? '',
              emoji:   x['emoji'] as String? ?? '🛒',
              montant: _fcfa(x['montant']),
            ),
        ],
        chargesDetail: [
          for (final x in _liste(j['charges_detail']))
            ChargeDetailRapport(
              libelle: x['libelle'] as String? ?? '',
              montant: _fcfa(x['montant']),
            ),
        ],
      );

  static PointTendance pointTendance(Map<String, dynamic> j) => PointTendance(
        jour:     DateTime.parse(j['jour'] as String),
        ca:       _fcfa(j['ca']),
        achats:   _fcfa(j['achats']),
        benefice: _fcfa(j['benefice']),
      );

  static PeriodeVentes periodeVentes(Map<String, dynamic> j) => PeriodeVentes(
        label:        j['label'] as String? ?? '',
        dateDebut:    DateTime.parse('${(j['date_debut'] as String).substring(0, 10)}T00:00:00.000Z'),
        ventes:       _fcfa(j['ventes']),
        achats:       _fcfa(j['achats']),
        marge:        _fcfa(j['marge']),
        nbCommandes:  (j['nb_commandes'] as num? ?? 0).toInt(),
      );

  static Restaurant restaurant(Map<String, dynamic> j) =>
      Restaurant(id: j['id'] as String, nom: j['nom'] as String? ?? '');

  static SeuilsAlertes seuilsAlertes(Map<String, dynamic> j) => SeuilsAlertes(
        seuilAchatsMensuel: _fcfa(j['seuil_achats_mensuel']),
        alerteSoldeNegatif: j['alerte_solde_negatif'] as bool? ?? false,
      );
}

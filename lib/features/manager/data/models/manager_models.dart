import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

import '../../../../core/utils/emojis_produits.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../domain/entities/analyses.dart';
import '../../domain/entities/arrete_caisse.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../../domain/entities/manager_entities.dart';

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
        articles: [
          for (final a in _liste(j['articles']))
            ArticleCatalogue(
              id: a['id'] as String,
              activiteId: j['id'] as String,
              nom: a['nom'] as String,
              prix: _fcfa(a['prix']),
              enVente: a['en_vente'] as bool? ?? true,
              suiviStock: a['suivi_stock'] as bool? ?? false,
              stock: a['stock'] as int? ?? 0,
              imageUrl: a['image_url'] as String?,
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
}

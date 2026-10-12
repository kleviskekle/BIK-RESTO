import '../../domain/entities/commande.dart';
import '../../domain/entities/produit.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/remise_caisse_statut.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

/// Les colonnes `numeric` arrivent en int ou en double : on arrondit au franc.
int _fcfa(Object? valeur) => (valeur as num? ?? 0).round();

abstract final class ProduitModel {
  static Produit depuisJson(Map<String, dynamic> json) => Produit(
        id: json['id'] as String,
        nom: json['nom'] as String,
        prix: _fcfa(json['prix_vente_cfa']),
        activiteId: json['activite_id'] as String,
        activiteNom: json['activite_nom'] as String,
        suiviStock: json['suivi_stock'] as bool? ?? false,
        stock: json['stock_actuel'] as int? ?? 0,
        imageUrl: json['image_url'] as String?,
        sansPreparation: json['poste_preparation'] == 'aucun',
        printerTarget: PrinterTarget.depuisCode(json['printer_target'] as String?),
        codeBarre: json['code_barre'] as String?,
      );
}

abstract final class CommandeModel {
  static CommandeCreee creeeDepuisJson(Map<String, dynamic> json) => CommandeCreee(
        id: json['id'] as String,
        numero: json['numero'] as int?,
        total: _fcfa(json['total_cfa']),
      );

  static CommandeResume resumeDepuisJson(Map<String, dynamic> json) => CommandeResume(
        id: json['id'] as String,
        numero: json['numero'] as int?,
        type: TypeCommande.depuisCode(json['type_commande'] as String?),
        numTable: json['num_table'] as String?,
        statut: StatutCommande.depuisCode(json['statut'] as String?),
        total: _fcfa(json['total_cfa']),
        nbArticles: json['nb_articles'] as int? ?? 0,
        creeLe: DateTime.parse(json['created_at'] as String).toLocal(),
        encaissee: json['encaissee'] as bool? ?? false,
        modePaiement: ModePaiement.depuisCode(json['mode_paiement'] as String?),
        preteLe: _date(json['prete_le']),
        recupereeLe: _date(json['recuperee_le']),
        lignes: [
          for (final l in (json['lignes'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>())
            ((l['quantite'] as num).toInt(), l['produit'] as String),
        ],
        remiseCaisseStatut: RemiseCaisseStatut.depuisCode(json['remise_caisse_statut'] as String?),
      );

  static DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();
}

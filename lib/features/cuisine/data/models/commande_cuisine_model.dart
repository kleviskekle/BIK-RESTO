import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

import '../../domain/entities/commande_cuisine.dart';

abstract final class CommandeCuisineModel {
  static TableauCuisine tableauDepuisJson(Map<String, dynamic> json) => TableauCuisine(
        posteImpose: PosteCuisine.depuisCode(json['poste'] as String?),
        commandes: [
          for (final c in (json['commandes'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>())
            depuisJson(c),
        ],
      );

  static CommandeCuisine depuisJson(Map<String, dynamic> json) => CommandeCuisine(
        id: json['id'] as String,
        numero: json['numero'] as int?,
        type: TypeCommande.depuisCode(json['type_commande'] as String?),
        numTable: json['num_table'] as String?,
        statut: StatutCommande.depuisCode(json['statut'] as String?),
        creeLe: DateTime.parse(json['created_at'] as String).toLocal(),
        serveuse: json['serveuse'] as String?,
        emetteurRole: json['emetteur_role'] as String?,
        total: (json['total_cfa'] as num?)?.round(),
        termineLe: json['termine_le'] == null ? null : DateTime.parse(json['termine_le'] as String).toLocal(),
        lignes: [
          for (final l in (json['lignes'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>())
            LigneCuisine(
              id: l['id'] as String,
              produit: l['produit'] as String,
              activiteId: l['activite_id'] as String,
              activite: l['activite'] as String,
              quantite: l['quantite'] as int,
              statut: StatutCuisine.depuisCode(l['statut'] as String?),
              prixUnitaire: (l['prix'] as num?)?.round(),
            ),
        ],
      );
}

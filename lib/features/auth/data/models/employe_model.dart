import '../../domain/entities/employe.dart';
import '../../domain/entities/role_employe.dart';
import '../../domain/repositories/auth_repository.dart';
import 'restaurant_model.dart';

abstract final class EmployeModel {
  static Employe depuisJson(Map<String, dynamic> json) => Employe(
        id: json['id'] as String,
        nom: (json['nom'] as String?)?.trim() ?? 'Sans nom',
        role: RoleEmploye.depuisBase(json['role'] as String?),
        restaurantId: json['restaurant_id'] as String?,
      );

  /// `{id, nom, role, restaurant_id, restaurant: {id, nom}}` (fonction SQL infos_employe).
  static SessionEmploye session(Map<String, dynamic> json) {
    final employe = depuisJson(json);
    final restaurant = json['restaurant'] is Map
        ? RestaurantModel.depuisJson(Map<String, dynamic>.from(json['restaurant'] as Map))
        : RestaurantModel.depuisJson({'id': employe.restaurantId ?? '', 'nom': null});
    return (employe: employe, restaurant: restaurant);
  }
}

import '../../domain/entities/restaurant.dart';

abstract final class RestaurantModel {
  static Restaurant depuisJson(Map<String, dynamic> json) => Restaurant(
        id: json['id'] as String,
        nom: (json['nom'] as String?)?.trim() ?? 'Établissement',
      );
}

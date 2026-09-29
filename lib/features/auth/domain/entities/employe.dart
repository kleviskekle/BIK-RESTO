import 'package:equatable/equatable.dart';

import 'role_employe.dart';

class Employe extends Equatable {
  const Employe({
    required this.id,
    required this.nom,
    required this.role,
    this.restaurantId,
  });

  final String id;
  final String nom;
  final RoleEmploye role;
  final String? restaurantId;

  /// Initiales affichées sur les tuiles de sélection (« Awa Diallo » -> « AD »).
  String get initiales {
    final mots = nom.trim().split(RegExp(r'\s+')).where((m) => m.isNotEmpty);
    return mots.take(2).map((m) => m[0].toUpperCase()).join();
  }

  @override
  List<Object?> get props => [id, nom, role, restaurantId];
}

import 'package:equatable/equatable.dart';

class Restaurant extends Equatable {
  const Restaurant({
    required this.id,
    required this.nom,
  });

  final String id;
  final String nom;

  @override
  List<Object?> get props => [id, nom];
}

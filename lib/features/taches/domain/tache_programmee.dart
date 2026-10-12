import 'package:equatable/equatable.dart';

enum StatutTache {
  pending,
  started,
  completed;

  static StatutTache parse(String? v) => switch (v) {
        'started' => started,
        'completed' => completed,
        _ => pending,
      };

  String get libelle => switch (this) {
        pending => 'En attente',
        started => 'En cours',
        completed => 'Terminée',
      };
}

enum RecurrenceTache {
  none,
  daily,
  weekly,
  monthly;

  static RecurrenceTache parse(String? v) => switch (v) {
        'daily' => daily,
        'weekly' => weekly,
        'monthly' => monthly,
        _ => none,
      };

  String get libelle => switch (this) {
        none => 'Unique',
        daily => 'Quotidien',
        weekly => 'Hebdomadaire',
        monthly => 'Mensuel',
      };

  String get code => switch (this) {
        none => 'none',
        daily => 'daily',
        weekly => 'weekly',
        monthly => 'monthly',
      };

  bool get recurrente => this != none;
}

class TacheProgrammee extends Equatable {
  const TacheProgrammee({
    required this.id,
    required this.title,
    this.description,
    this.assignedToUserId,
    this.assignedToUserName,
    required this.executionTime,
    required this.status,
    required this.recurrence,
    required this.createdBy,
    required this.createdAt,
  });

  final String id;
  final String title;
  final String? description;

  /// null = assignée à toute l'équipe.
  final String? assignedToUserId;

  /// Nom du membre (renseigné par la requête manager, non disponible côté serveuse).
  final String? assignedToUserName;

  final DateTime executionTime;
  final StatutTache status;
  final RecurrenceTache recurrence;
  final String createdBy;
  final DateTime createdAt;

  /// Vraie si la tâche est due depuis moins de 2 heures (fenêtre de grâce pour alertes).
  bool get estDepassee =>
      executionTime.isBefore(DateTime.now()) &&
      executionTime.isAfter(DateTime.now().subtract(const Duration(hours: 2)));

  @override
  List<Object?> get props => [id, title, status, executionTime, assignedToUserId, recurrence];
}

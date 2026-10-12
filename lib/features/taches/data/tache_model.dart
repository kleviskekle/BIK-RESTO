import '../domain/tache_programmee.dart';

abstract final class TacheModel {
  static DateTime? _date(Object? v) =>
      v == null ? null : DateTime.parse(v as String).toLocal();

  static TacheProgrammee fromMap(Map<String, dynamic> j) => TacheProgrammee(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        description: j['description'] as String?,
        assignedToUserId: j['assigned_to_user_id'] as String?,
        assignedToUserName: j['assigned_to_user_name'] as String?,
        executionTime: _date(j['execution_time'])!,
        status: StatutTache.parse(j['status'] as String?),
        recurrence: RecurrenceTache.parse(j['recurrence'] as String?),
        createdBy: j['created_by'] as String? ?? '',
        createdAt: _date(j['created_at'])!,
      );
}

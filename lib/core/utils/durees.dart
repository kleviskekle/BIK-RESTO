/// Durées courtes en français : « 45 s », « 3 min 20 s », « 1 h 05 ».
abstract final class Durees {
  static String court(Duration d) {
    final s = d.inSeconds.abs();
    if (s < 60) return '$s s';
    if (s < 3600) {
      final m = s ~/ 60;
      final r = s % 60;
      return r == 0 ? '$m min' : '$m min ${r.toString().padLeft(2, '0')} s';
    }
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    return '$h h ${m.toString().padLeft(2, '0')}';
  }
}

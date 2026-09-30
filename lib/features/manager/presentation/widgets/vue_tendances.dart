import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/rapport_entities.dart';
import '../controllers/manager_providers.dart';

// Helpers de formatage de dates (sans dépendance à initializeDateFormatting)
const _moisCourts = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
];
String _dMmc(DateTime d) => '${d.day} ${_moisCourts[d.month - 1]}';
String _dMmcAnnee(DateTime d) => '${d.day} ${_moisCourts[d.month - 1]} ${d.year}';
String _jourMois(DateTime d) => '${d.day}/${d.month.toString().padLeft(2, '0')}';

/// Courbes de tendance CA / Achats / Bénéfice sur les 30 derniers jours.
class VueTendances extends ConsumerWidget {
  const VueTendances({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tendancesAsync = ref.watch(tendances30jProvider);

    return tendancesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) =>
          Center(child: Text('Erreur : $e', style: const TextStyle(color: Neon.crimson))),
      data: (points) => points.isEmpty
          ? const Center(child: Text('Aucune donnée sur 30 jours'))
          : _CorpsTendances(points: points),
    );
  }
}

// ── Corps ─────────────────────────────────────────────────────────────────────

class _CorpsTendances extends StatelessWidget {
  const _CorpsTendances({required this.points});

  final List<PointTendance> points;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Tendances — 30 derniers jours',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          '${_dMmc(points.first.jour)} → ${_dMmcAnnee(points.last.jour)}',
          style: const TextStyle(color: Neon.gris, fontSize: 12),
        ),
        const SizedBox(height: 16),
        const _Legende(),
        const SizedBox(height: 12),
        SizedBox(
          height: 240,
          child: _GrapehiqueLignes(points: points),
        ),
        const SizedBox(height: 24),
        _TableauResume(points: points),
      ],
    );
  }
}

// ── Légende ───────────────────────────────────────────────────────────────────

class _Legende extends StatelessWidget {
  const _Legende();

  @override
  Widget build(BuildContext context) {
    return const Wrap(
      spacing: 20,
      children: [
        _ItemLegende(couleur: Neon.cyan, label: 'CA'),
        _ItemLegende(couleur: Neon.ambre, label: 'Achats'),
        _ItemLegende(couleur: Neon.emeraude, label: 'Bénéfice'),
      ],
    );
  }
}

class _ItemLegende extends StatelessWidget {
  const _ItemLegende({required this.couleur, required this.label});

  final Color couleur;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 16, height: 3, color: couleur),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 12)),
    ]);
  }
}

// ── Graphique principal ───────────────────────────────────────────────────────

class _GrapehiqueLignes extends StatelessWidget {
  const _GrapehiqueLignes({required this.points});

  final List<PointTendance> points;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return CustomPaint(
      painter: _CourbesPainter(points: points, isDark: isDark),
      child: const SizedBox.expand(),
    );
  }
}

class _CourbesPainter extends CustomPainter {
  _CourbesPainter({required this.points, required this.isDark});

  final List<PointTendance> points;
  final bool isDark;

  static const _padLeft = 72.0;
  static const _padRight = 12.0;
  static const _padTop = 12.0;
  static const _padBottom = 36.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final drawW = size.width - _padLeft - _padRight;
    final drawH = size.height - _padTop - _padBottom;

    // Valeurs max pour l'échelle Y
    final maxVal = points.fold(
        0,
        (m, p) => math.max(m,
            math.max(p.ca, math.max(p.achats, p.benefice.abs()))));
    if (maxVal == 0) return;

    final gridColor = isDark
        ? Colors.white.withAlpha(20)
        : Colors.black.withAlpha(15);
    final labelColor =
        isDark ? Colors.white54 : Colors.black45;

    // Grille horizontale (5 lignes)
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (int i = 0; i <= 4; i++) {
      final y = _padTop + drawH * (1 - i / 4);
      canvas.drawLine(
          Offset(_padLeft, y), Offset(_padLeft + drawW, y), gridPaint);
      final valLabel = Fcfa.formater(maxVal * i ~/ 4);
      _drawText(canvas, valLabel, Offset(_padLeft - 4, y - 6),
          color: labelColor, size: 8, align: TextAlign.right, maxWidth: 68);
    }

    // Axe X (dates : 1 label tous les ~5 jours)
    final step = math.max(1, (points.length / 6).ceil());
    for (int i = 0; i < points.length; i += step) {
      final x = _padLeft + drawW * i / (points.length - 1);
      final label = _jourMois(points[i].jour);
      _drawText(canvas, label,
          Offset(x - 14, size.height - _padBottom + 6),
          color: labelColor, size: 8, maxWidth: 28);
    }

    // Courbes
    _drawCourbe(canvas, points.map((p) => p.ca.toDouble()).toList(),
        drawW, drawH, maxVal.toDouble(), Neon.cyan);
    _drawCourbe(canvas, points.map((p) => p.achats.toDouble()).toList(),
        drawW, drawH, maxVal.toDouble(), Neon.ambre);
    _drawCourbe(canvas,
        points.map((p) => math.max(0, p.benefice).toDouble()).toList(),
        drawW, drawH, maxVal.toDouble(), Neon.emeraude);
  }

  void _drawCourbe(Canvas canvas, List<double> valeurs, double drawW,
      double drawH, double maxVal, Color couleur) {
    if (valeurs.length < 2) return;
    final paint = Paint()
      ..color = couleur
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    for (int i = 0; i < valeurs.length; i++) {
      final x = _padLeft + drawW * i / (valeurs.length - 1);
      final y = _padTop + drawH * (1 - valeurs[i] / maxVal);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  void _drawText(Canvas canvas, String text, Offset offset,
      {required Color color,
      required double size,
      TextAlign align = TextAlign.left,
      double maxWidth = 60}) {
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(color: color, fontSize: size)),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout(maxWidth: maxWidth);
    tp.paint(canvas,
        align == TextAlign.right
            ? Offset(offset.dx - tp.width, offset.dy)
            : offset);
  }

  @override
  bool shouldRepaint(covariant _CourbesPainter old) =>
      old.points != points || old.isDark != isDark;
}

// ── Tableau récapitulatif ─────────────────────────────────────────────────────

class _TableauResume extends StatelessWidget {
  const _TableauResume({required this.points});

  final List<PointTendance> points;

  int get _totalCA => points.fold(0, (s, p) => s + p.ca);
  int get _totalAchats => points.fold(0, (s, p) => s + p.achats);
  int get _totalBenefice => points.fold(0, (s, p) => s + p.benefice);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Cumul 30 jours',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 12),
          _LigneCumul('CA total', Fcfa.formater(_totalCA), Neon.cyan),
          _LigneCumul('Achats total', Fcfa.formater(_totalAchats), Neon.ambre),
          _LigneCumul(
            'Bénéfice net',
            Fcfa.formater(_totalBenefice),
            _totalBenefice >= 0 ? Neon.emeraude : Neon.crimson,
          ),
        ],
      ),
    );
  }
}

class _LigneCumul extends StatelessWidget {
  const _LigneCumul(this.label, this.valeur, this.couleur);

  final String label;
  final String valeur;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Neon.gris)),
          Text(valeur,
              style: TextStyle(
                  fontWeight: FontWeight.bold, color: couleur)),
        ],
      ),
    );
  }
}

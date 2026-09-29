import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Bouton « glisser vers la droite pour confirmer » : la poignée doit être
/// amenée au bout de la piste (85 %) ; relâchée avant, elle revient.
/// Les lecteurs d'écran disposent d'une action équivalente (double tap).
class GlisserPourConfirmer extends StatefulWidget {
  const GlisserPourConfirmer({
    super.key,
    required this.texte,
    required this.onConfirme,
    this.couleur,
  });

  final String texte;

  /// Appelée une fois la poignée au bout ; la poignée reste au bout pendant
  /// l'appel puis revient au départ.
  final Future<void> Function() onConfirme;
  final Color? couleur;

  @override
  State<GlisserPourConfirmer> createState() => _GlisserPourConfirmerState();
}

class _GlisserPourConfirmerState extends State<GlisserPourConfirmer> {
  static const _hauteur = 68.0;
  static const _marge = 4.0;
  static const _seuil = 0.85;

  double _position = 0;
  bool _glisse = false;
  bool _occupe = false;

  Future<void> _confirmer(double course) async {
    if (_occupe) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _occupe = true;
      _position = course;
    });
    try {
      await widget.onConfirme();
    } finally {
      if (mounted) {
        setState(() {
          _occupe = false;
          _position = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleur = widget.couleur ?? theme.colorScheme.primary;

    return LayoutBuilder(builder: (context, contraintes) {
      final poignee = _hauteur - 2 * _marge;
      final course = (contraintes.maxWidth - poignee - 2 * _marge).clamp(0.0, double.infinity);
      final progres = course == 0 ? 0.0 : _position / course;

      return Semantics(
        button: true,
        label: widget.texte,
        hint: 'Glisser vers la droite, ou toucher deux fois pour confirmer',
        onTap: _occupe ? null : () => _confirmer(course),
        excludeSemantics: true,
        child: Container(
          height: _hauteur,
          decoration: BoxDecoration(
            color: couleur.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(_hauteur / 2),
            border: Border.all(color: couleur, width: 2),
          ),
          child: Stack(
            children: [
              // Remplissage derrière la poignée
              AnimatedContainer(
                duration: _glisse ? Duration.zero : const Duration(milliseconds: 250),
                width: _position + poignee + 2 * _marge,
                decoration: BoxDecoration(
                  color: couleur.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(_hauteur / 2),
                ),
              ),
              Center(
                child: Padding(
                  padding: EdgeInsets.only(left: poignee),
                  child: Opacity(
                    opacity: (1 - progres * 1.4).clamp(0.0, 1.0),
                    child: Text(
                      widget.texte,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration: _glisse ? Duration.zero : const Duration(milliseconds: 250),
                curve: Curves.easeOutBack,
                left: _marge + _position,
                top: _marge,
                child: GestureDetector(
                  onHorizontalDragStart: _occupe ? null : (_) => setState(() => _glisse = true),
                  onHorizontalDragUpdate: _occupe
                      ? null
                      : (d) => setState(() => _position = (_position + d.delta.dx).clamp(0.0, course)),
                  onHorizontalDragEnd: _occupe
                      ? null
                      : (_) {
                          setState(() => _glisse = false);
                          if (course > 0 && _position >= course * _seuil) {
                            _confirmer(course);
                          } else {
                            setState(() => _position = 0);
                          }
                        },
                  child: Container(
                    key: const ValueKey('poignee-glisser'),
                    width: poignee,
                    height: poignee,
                    decoration: BoxDecoration(
                      color: couleur,
                      shape: BoxShape.circle,
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))
                      ],
                    ),
                    child: _occupe
                        ? const Padding(
                            padding: EdgeInsets.all(18),
                            child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
                          )
                        : const Icon(Icons.double_arrow_rounded, color: Colors.white, size: 32),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

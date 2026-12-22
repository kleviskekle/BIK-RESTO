import 'package:flutter/material.dart';

/// Barre de navigation du bas qui reste lisible sur téléphone.
///
/// Les libellés gardent leur taille normale quand il y a la place ; sur un
/// écran étroit, la taille du texte baisse juste assez pour qu'aucun mot ne
/// soit coupé en plein milieu (« Perform-ance »). Un libellé de plusieurs mots
/// (« Stocks cuisine ») peut passer sur deux lignes, jamais un mot seul.
class BarreNavigationAdaptee extends StatelessWidget {
  const BarreNavigationAdaptee({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<NavigationDestination> destinations;

  /// Taille minimale du texte : en dessous, on laisse le texte passer à la ligne.
  static const tailleMin = 9.0;

  @override
  Widget build(BuildContext context) {
    final themeBarre = NavigationBarTheme.of(context);
    final base = Theme.of(context).textTheme.labelMedium ?? const TextStyle(fontSize: 12);
    TextStyle styleLibelle(Set<WidgetState> etats) => base.merge(themeBarre.labelTextStyle?.resolve(etats));

    return LayoutBuilder(builder: (context, contraintes) {
      final largeurCase = contraintes.maxWidth / destinations.length - 8;
      final scaler = MediaQuery.textScalerOf(context);
      // Le libellé actif est en gras : c'est lui qui est le plus large.
      final styleActif = styleLibelle({WidgetState.selected});
      final mots = [
        for (final d in destinations) ...d.label.split(RegExp(r'\s+')),
      ];

      double largeurMax(double taille) {
        var max = 0.0;
        for (final mot in mots) {
          final peintre = TextPainter(
            text: TextSpan(text: mot, style: styleActif.copyWith(fontSize: taille)),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          if (peintre.width > max) max = peintre.width;
          peintre.dispose();
        }
        return max;
      }

      final tailleNormale = styleActif.fontSize ?? 12;
      var taille = tailleNormale;
      while (taille > tailleMin && largeurMax(taille) > largeurCase) {
        taille -= 0.5;
      }

      final barre = NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onDestinationSelected,
        destinations: destinations,
      );
      if (taille == tailleNormale) return barre;
      return NavigationBarTheme(
        data: themeBarre.copyWith(
          labelTextStyle: WidgetStateProperty.resolveWith(
            (etats) => styleLibelle(etats).copyWith(fontSize: taille),
          ),
        ),
        child: barre,
      );
    });
  }
}

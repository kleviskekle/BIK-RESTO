import 'package:flutter/material.dart';

/// Palette neutre (zinc) + accent ambré de la prise de commande.
abstract final class Neutres {
  static const fond = Color(0xFFFAFAFA);
  static const zinc100 = Color(0xFFF4F4F5);
  static const zinc200 = Color(0xFFE4E4E7);
  static const zinc500 = Color(0xFF71717A);
  static const zinc900 = Color(0xFF18181B);
  static const ambre = Color(0xFFF97316);
  static const ambreFonce = Color(0xFFEA580C);
}

/// Palette « Dark Cyber » de l'espace manager : fond obsidienne, cartes en
/// verre dépoli, accents néon porteurs de sens.
abstract final class Neon {
  /// Palette sombre (défaut) ou claire, selon le mode d'affichage choisi
  /// (cf. [modeAffichageProvider]). Positionné par l'application avant la
  /// construction des écrans ; l'arbre est reconstruit à chaque changement.
  static bool sombre = true;

  static Color get fond => sombre ? const Color(0xFF09090B) : const Color(0xFFF4F4F5);
  static Color get fondBarre => sombre ? const Color(0xFF0C0C0E) : const Color(0xFFFFFFFF);
  static Color get carte => sombre ? const Color(0xFF121215) : const Color(0xFFFFFFFF);
  static Color get carteHaute => sombre ? const Color(0xFF18181B) : const Color(0xFFFAFAFA);
  static Color get bordure => sombre ? const Color(0xFF27272A) : const Color(0xFFE4E4E7);
  static Color get texte => sombre ? const Color(0xFFFAFAFA) : const Color(0xFF18181B);
  static Color get gris => sombre ? const Color(0xFFA1A1AA) : const Color(0xFF71717A);

  /// Encaissé, réussite.
  static const emeraude = Color(0xFF10B981);

  /// Trafic : ticket moyen, commandes, actions principales.
  static const cyan = Color(0xFF06B6D4);

  /// Reste à encaisser, avertissements.
  static const ambre = Color(0xFFF97316);

  /// Annulations, erreurs.
  static const crimson = Color(0xFFEF4444);

  /// Chiffres : police à chasse fixe (esprit data-visualisation).
  static const chiffres = TextStyle(
    fontFamily: 'monospace',
    fontFamilyFallback: ['RobotoMono', 'JetBrains Mono', 'Menlo', 'Consolas'],
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

/// Identité visuelle de chaque poste de travail.
enum Ambiance {
  /// Serveuses / vente au comptoir : chaleureux, lumineux (pêche, crème, ambre).
  serveuse,

  /// Écran cuisine : sombre à fort contraste (#121212, blanc / jaune).
  cuisine,

  /// Brochettier : grillades (rouge brique, anthracite, ambre).
  grill,

  /// Manager / admin : tableau de bord exécutif (bleu nuit, ardoise, blanc).
  manager,
}

/// Apparence choisie dans l'application.
enum ModeAffichage {
  /// Ambiance d'origine de chaque poste (serveuse claire, manager sombre…).
  auto,

  /// Tout en clair.
  clair,

  /// Tout en sombre.
  sombre,
}

abstract final class AppTheme {
  static const Color _primaire = Color(0xFFE65100); // écrans d'accueil (connexion)

  /// Mode courant, positionné par l'application (cf. modeAffichageProvider).
  static ModeAffichage mode = ModeAffichage.auto;

  /// Applique un mode : palette [Neon] et thèmes d'ambiance.
  static void appliquerMode(ModeAffichage m) {
    mode = m;
    Neon.sombre = m != ModeAffichage.clair;
  }

  static ThemeData clair() => _base(ColorScheme.fromSeed(seedColor: _primaire));

  static ThemeData sombre() => _base(ColorScheme.fromSeed(seedColor: _primaire, brightness: Brightness.dark));

  static ThemeData ambiance(Ambiance a) => switch ((mode, a)) {
        (ModeAffichage.sombre, Ambiance.serveuse) =>
          _manager(accent: Neutres.ambre, surAccent: Colors.black),
        (ModeAffichage.clair, Ambiance.cuisine) =>
          _base(ColorScheme.fromSeed(seedColor: const Color(0xFFCA8A04))),
        (ModeAffichage.clair, Ambiance.grill) =>
          _base(ColorScheme.fromSeed(seedColor: const Color(0xFFB23A2B))),
        (_, Ambiance.serveuse) => _serveuse(),
        (_, Ambiance.cuisine) => _cuisine(),
        (_, Ambiance.grill) => _grill(),
        (_, Ambiance.manager) => _manager(),
      };

  // ---------------------------------------------------------------------------

  /// Prise de commande : neutre et épuré (zinc) + un seul accent orange ambré
  /// réservé aux actions principales et aux alertes.
  static ThemeData _serveuse() {
    final c = ColorScheme.fromSeed(seedColor: Neutres.ambre).copyWith(
      // Fonds pleins avec texte blanc : #EA580C (contraste 3,6:1, lisible en
      // gras) ; #F97316 pour les accents (points, bordures, sélection).
      primary: Neutres.ambreFonce,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFFFEDD5),
      onPrimaryContainer: const Color(0xFF7C2D12),
      secondary: Neutres.zinc900,
      onSecondary: Colors.white,
      secondaryContainer: Neutres.zinc100,
      onSecondaryContainer: Neutres.zinc900,
      tertiary: Neutres.ambre,
      onTertiary: Colors.white,
      surface: Neutres.fond,
      onSurface: Neutres.zinc900,
      onSurfaceVariant: Neutres.zinc500,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Neutres.fond,
      surfaceContainer: Neutres.zinc100,
      surfaceContainerHigh: Neutres.zinc100,
      surfaceContainerHighest: Neutres.zinc200,
      outline: const Color(0xFFA1A1AA),
      outlineVariant: Neutres.zinc200,
    );
    return _base(c).copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: Neutres.fond,
        foregroundColor: Neutres.zinc900,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Neutres.zinc900),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Neutres.zinc200),
        ),
      ),
      // Navigation du bas épurée : fond blanc, pas de surbrillance lourde ;
      // onglet actif = icône ambrée + texte en gras (+ point, cf. écran).
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith(
          (etats) => IconThemeData(
            color: etats.contains(WidgetState.selected) ? Neutres.ambreFonce : Neutres.zinc500,
            size: 24,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (etats) => etats.contains(WidgetState.selected)
              ? const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Neutres.zinc900)
              : const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Neutres.zinc500),
        ),
      ),
    );
  }

  /// Ombre subtile des cartes (#08000000, flou 8, décalage 2).
  static const ombreCarte = [BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))];

  static ThemeData _cuisine() {
    const fond = Color(0xFF121212);
    final c = ColorScheme.fromSeed(seedColor: const Color(0xFFFFD600), brightness: Brightness.dark).copyWith(
      primary: const Color(0xFFFFD600), // jaune
      onPrimary: Colors.black,
      primaryContainer: const Color(0xFF3A3000),
      onPrimaryContainer: const Color(0xFFFFE97A),
      secondaryContainer: const Color(0xFF2E2E2E),
      onSecondaryContainer: Colors.white,
      surface: fond,
      onSurface: Colors.white,
      onSurfaceVariant: const Color(0xFFBDBDBD),
      surfaceContainerLowest: const Color(0xFF0A0A0A),
      surfaceContainerLow: const Color(0xFF1A1A1A),
      surfaceContainer: const Color(0xFF1E1E1E),
      surfaceContainerHigh: const Color(0xFF262626),
      surfaceContainerHighest: const Color(0xFF2E2E2E),
      outline: const Color(0xFF6B6B6B),
      outlineVariant: const Color(0xFF3A3A3A),
      error: const Color(0xFFFF6B6B),
    );
    return _base(c).copyWith(
      scaffoldBackgroundColor: fond,
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0A0A0A),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      cardTheme: CardThemeData(color: c.surfaceContainer, elevation: 0),
    );
  }

  static ThemeData _grill() {
    const anthracite = Color(0xFF1C1B1A);
    final c = ColorScheme.fromSeed(seedColor: const Color(0xFFB23A2B), brightness: Brightness.dark).copyWith(
      primary: const Color(0xFFC8452F), // rouge brique (texte blanc 4,9:1)
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFF5A1D14),
      onPrimaryContainer: const Color(0xFFFFD9CF),
      secondary: const Color(0xFFF2A33A), // ambre
      onSecondary: Colors.black,
      secondaryContainer: const Color(0xFF3D2A12),
      onSecondaryContainer: const Color(0xFFFFDDB0),
      surface: anthracite,
      onSurface: const Color(0xFFF5EFEA),
      onSurfaceVariant: const Color(0xFFC9BEB6),
      surfaceContainerLowest: const Color(0xFF121110),
      surfaceContainerLow: const Color(0xFF211F1D),
      surfaceContainer: const Color(0xFF262422),
      surfaceContainerHigh: const Color(0xFF302D2A),
      surfaceContainerHighest: const Color(0xFF3A3632),
      outline: const Color(0xFF7A6F66),
      outlineVariant: const Color(0xFF45403B),
    );
    return _base(c).copyWith(
      scaffoldBackgroundColor: anthracite,
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF121110),
        foregroundColor: Color(0xFFF2A33A),
        elevation: 0,
      ),
      cardTheme: CardThemeData(color: c.surfaceContainer, elevation: 0),
    );
  }

  /// Espace manager : « Dark Cyber » (fond obsidienne, cartes #121215 à
  /// bordure fine #27272A, accents néon cyan / émeraude / ambre / crimson).
  static ThemeData _manager({Color accent = Neon.cyan, Color surAccent = const Color(0xFF042F2E)}) {
    final sombre = Neon.sombre;
    final base = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: sombre ? Brightness.dark : Brightness.light,
    );
    final c = (sombre
            ? base.copyWith(
                primaryContainer: const Color(0xFF083344),
                onPrimaryContainer: const Color(0xFFA5F3FC),
                secondaryContainer: const Color(0xFF052E22),
                onSecondaryContainer: const Color(0xFFA7F3D0),
                errorContainer: const Color(0xFF3B0D0D),
                onErrorContainer: const Color(0xFFFECACA),
                surfaceContainerHigh: const Color(0xFF1F1F23),
                outline: const Color(0xFF52525B),
              )
            : base.copyWith(
                surfaceContainerHigh: const Color(0xFFF4F4F5),
                outline: const Color(0xFFA1A1AA),
              ))
        .copyWith(
      primary: accent,
      onPrimary: surAccent, // texte sombre sur l'accent (contraste élevé)
      secondary: Neon.emeraude,
      onSecondary: const Color(0xFF022C22),
      tertiary: Neon.ambre,
      onTertiary: Colors.black,
      error: Neon.crimson,
      onError: Colors.white,
      surface: Neon.fond,
      onSurface: Neon.texte,
      onSurfaceVariant: Neon.gris,
      surfaceContainerLowest: Neon.carte,
      surfaceContainerLow: Neon.carte,
      surfaceContainer: Neon.carteHaute,
      surfaceContainerHighest: Neon.bordure,
      outlineVariant: Neon.bordure,
    );
    return _base(c).copyWith(
      scaffoldBackgroundColor: Neon.fond,
      appBarTheme: AppBarTheme(
        backgroundColor: Neon.fond,
        foregroundColor: Neon.texte,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: Border(bottom: BorderSide(color: Neon.bordure)),
      ),
      cardTheme: CardThemeData(
        color: Neon.carte,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Neon.bordure),
        ),
      ),
      dialogTheme: DialogThemeData(backgroundColor: Neon.carteHaute, surfaceTintColor: Colors.transparent),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: Neon.carteHaute, surfaceTintColor: Colors.transparent),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Neon.fondBarre,
        indicatorColor: accent.withValues(alpha: 0.16),
        selectedIconTheme: IconThemeData(color: accent),
        unselectedIconTheme: IconThemeData(color: Neon.gris),
        selectedLabelTextStyle: TextStyle(color: Neon.texte, fontWeight: FontWeight.w700, fontSize: 12),
        unselectedLabelTextStyle: TextStyle(color: Neon.gris, fontSize: 12),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Neon.fondBarre,
        surfaceTintColor: Colors.transparent,
        indicatorColor: accent.withValues(alpha: 0.16),
        iconTheme: WidgetStateProperty.resolveWith(
          (etats) => IconThemeData(color: etats.contains(WidgetState.selected) ? accent : Neon.gris),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (etats) => etats.contains(WidgetState.selected)
              ? TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Neon.texte)
              : TextStyle(fontSize: 12, color: Neon.gris),
        ),
      ),
      dividerTheme: DividerThemeData(color: Neon.bordure),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: Neon.carteHaute,
        contentTextStyle: TextStyle(color: Neon.texte),
        actionTextColor: accent,
      ),
    );
  }

  static ThemeData _base(ColorScheme couleurs) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: couleurs,
      scaffoldBackgroundColor: couleurs.surface,
      visualDensity: VisualDensity.standard,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }
}

/// Applique l'ambiance d'un poste à tout ce qui est en dessous (y compris
/// les dialogues et tiroirs ouverts depuis cet écran).
class AmbianceRole extends StatelessWidget {
  // Le mode (AppTheme.mode) est appliqué par l'application, qui reconstruit
  // tout l'arbre quand il change.
  const AmbianceRole({super.key, required this.ambiance, required this.child});

  final Ambiance ambiance;
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(data: AppTheme.ambiance(ambiance), child: child);
}

/// Couleurs d'état (préparation, retard, encaissement) lisibles dans les
/// thèmes clairs comme sombres. Toujours accompagnées d'une icône ou d'un texte.
abstract final class CouleursEtat {
  static bool _sombre(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

  static Color ok(BuildContext c) => _sombre(c) ? const Color(0xFF4ADE80) : const Color(0xFF15803D);

  static Color attention(BuildContext c) => _sombre(c) ? const Color(0xFFFB923C) : const Color(0xFFC2410C);

  static Color retard(BuildContext c) => _sombre(c) ? const Color(0xFFF87171) : const Color(0xFFB91C1C);
}

import 'package:flutter/material.dart';

import '../../core/config/app_constants.dart';
import '../../core/theme/app_theme.dart';

/// Logo « BIK Resto » : pictogramme, « BIK » en gras accentué, « Resto »
/// en regular, et la signature « Business Intelligence By Klevis » en
/// sous-texte fin et discret.
class MarqueBik extends StatelessWidget {
  const MarqueBik({super.key, this.taille = 30, this.avecIcone = true});

  /// Taille du titre ; le reste en découle.
  final double taille;
  final bool avecIcone;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final sombre = Theme.of(context).brightness == Brightness.dark;
    // #A1A1AA sur fond sombre ; un gris un peu plus soutenu sur fond clair
    // pour rester lisible à 11-12 pt.
    final gris = sombre ? Neon.gris : Neutres.zinc500;
    final accent = sombre ? Neon.cyan : Neutres.ambreFonce;

    return Semantics(
      label: AppConstants.nomComplet,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (avecIcone) ...[
            // Logo officiel (Concept 1 « Monolith B »), rendu depuis assets/images/logo.svg
            Image.asset(
              'assets/images/logo.png',
              key: const ValueKey('logo-bik'),
              width: taille * 2.6,
              height: taille * 2.6,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => Icon(Icons.insights_rounded, size: taille * 1.6, color: accent),
            ),
            SizedBox(height: taille * 0.5),
          ],
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'BIK',
                  style: TextStyle(fontWeight: FontWeight.w900, color: accent, letterSpacing: -0.5),
                ),
                TextSpan(
                  text: ' Resto',
                  style: TextStyle(fontWeight: FontWeight.w400, color: couleurs.onSurface, letterSpacing: -0.3),
                ),
              ],
            ),
            key: const ValueKey('marque-bik'),
            style: TextStyle(fontSize: taille),
          ),
          SizedBox(height: taille * 0.12),
          Text(
            AppConstants.signature,
            style: TextStyle(
              fontSize: taille >= 26 ? 12 : 11,
              fontWeight: FontWeight.w300,
              letterSpacing: 0.6,
              color: gris,
            ),
          ),
        ],
      ),
    );
  }
}

/// « Profil et à propos » : employé connecté + identité de l'application.
Future<void> afficherProfilEtAPropos(
  BuildContext context, {
  String? employe,
  String? role,
  String? etablissement,
  VoidCallback? onDeconnexion,
}) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final theme = Theme.of(context);
        final couleurs = theme.colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (employe != null) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: couleurs.primaryContainer,
                      foregroundColor: couleurs.onPrimaryContainer,
                      child: const Icon(Icons.person_outline),
                    ),
                    title: Text(employe, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text([if (role != null) role, if (etablissement != null) etablissement].join(' · ')),
                  ),
                  if (onDeconnexion != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        onDeconnexion();
                      },
                      icon: const Icon(Icons.logout),
                      label: const Text('Se déconnecter'),
                    ),
                  const Divider(height: 32),
                ],
                const MarqueBik(taille: 24),
                const SizedBox(height: 14),
                Text(
                  'Prise de commande, écrans de préparation, caisse et pilotage du restaurant.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: couleurs.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Text(
                  '${AppConstants.nomComplet}\nVersion ${AppConstants.version}',
                  key: const ValueKey('a-propos-bik'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: couleurs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        );
      },
    );

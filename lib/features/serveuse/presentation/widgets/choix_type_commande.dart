import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

/// Étape 2 du tunnel de validation : fiche glissée depuis le bas, choix
/// exclusif « Sur place » ou « À emporter », sans récapitulatif ni envoi.
/// null si la serveuse ferme la fiche (retour au panier).
Future<TypeCommande?> choisirTypeCommande(BuildContext context) => showModalBottomSheet<TypeCommande>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const ChoixTypeCommande(),
    );

class ChoixTypeCommande extends StatelessWidget {
  const ChoixTypeCommande({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 12, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // En-tête : titre, sous-titre discret, fermeture ✕
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Type de service',
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Sélectionnez le mode de service',
                        style: theme.textTheme.bodyMedium?.copyWith(color: couleurs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Fermer',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                  style: IconButton.styleFrom(backgroundColor: couleurs.surfaceContainerHighest),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                children: [
                  _CarteOption(
                    type: TypeCommande.surPlace,
                    icone: Icons.restaurant,
                    titre: 'Sur place',
                    sousTitre: 'Service à table',
                    couleur: couleurs.primary,
                  ),
                  const SizedBox(height: 12),
                  _CarteOption(
                    type: TypeCommande.emporter,
                    icone: Icons.shopping_bag_outlined,
                    titre: 'À emporter',
                    sousTitre: 'Emballage rapide',
                    couleur: couleurs.tertiary,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grande carte d'option : icône colorée, titre en gras, sous-titre léger,
/// fond teinté, bordure subtile, ombre douce et effet au toucher.
class _CarteOption extends StatelessWidget {
  const _CarteOption({
    required this.type,
    required this.icone,
    required this.titre,
    required this.sousTitre,
    required this.couleur,
  });

  final TypeCommande type;
  final IconData icone;
  final String titre;
  final String sousTitre;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final fond = Color.alphaBlend(couleur.withValues(alpha: 0.06), couleurs.surfaceContainerLowest);

    return Material(
      key: ValueKey('choix-${type.name}'),
      color: fond,
      elevation: 1.5,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: couleur.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        splashColor: couleur.withValues(alpha: 0.18),
        highlightColor: couleur.withValues(alpha: 0.10),
        onTap: () {
          HapticFeedback.selectionClick();
          Navigator.pop(context, type);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: couleur.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(16)),
                child: SizedBox.square(dimension: 60, child: Icon(icone, size: 32, color: couleur)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titre, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(
                      sousTitre,
                      style: theme.textTheme.bodyMedium?.copyWith(color: couleurs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: couleur),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/alertes_sonores.dart';
import '../domain/mise_en_place.dart';
import 'alerte_mise_en_place.dart' show texteAttendus;
import 'mise_en_place_providers.dart';

const _vert = Color(0xFF16A34A);
const _orange = Color(0xFFF59E0B);
const _rouge = Color(0xFFDC2626);

/// « Lot de 4 shawarmas proposé il y a 12 min, pas encore lancé ».
String texteRetard(EtatPreparation p) =>
    'Lot de ${quantiteDe(p.nom, p.propositionQuantite ?? 0)} proposé il y a ${p.attenteMin ?? 0} min, '
    'pas encore lancé : relancez la cuisine.';

/// Ligne d'état du suivi (sans le bilan).
String texteSuivi(EtatPreparation p) {
  if (p.enRetard) return texteRetard(p);
  if (p.doitRetirer) return '${quantiteDe(p.nom, p.aRetirer)} à retirer : préparés depuis plus de ${p.conservationMin} min.';
  if (p.aLancer) {
    final depuis = p.attenteMin == null || p.attenteMin == 0 ? 'à l’instant' : 'il y a ${p.attenteMin} min';
    return 'Lot de ${quantiteDe(p.nom, p.propositionQuantite ?? 0)} proposé à la cuisine $depuis.';
  }
  if (p.restants > 0) return '${p.restants} prêt${p.restants > 1 ? 's' : ''} à toaster.';
  return p.raison.explication;
}

// ═════════════════════════════════════════════════════════════════════════════
// Suivi du gérant et de l'admin : bandeau discret (pas de plein écran, pas de
// sonnerie), bilan du jour, et rappel quand un lot proposé attend trop.
// ═════════════════════════════════════════════════════════════════════════════

class CarteMiseEnPlace extends ConsumerWidget {
  const CarteMiseEnPlace({super.key, this.restaurantId, this.onOuvrir});

  /// null = établissement de l'utilisateur connecté.
  final String? restaurantId;
  final VoidCallback? onOuvrir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rappel : une notification par lot en retard, sans bip.
    ref.listen(etatMiseEnPlaceProvider(restaurantId), (avant, apres) {
      final deja = {
        for (final p in avant?.valueOrNull?.preparations ?? const <EtatPreparation>[])
          if (p.enRetard) p.cleAction,
      };
      for (final p in apres.valueOrNull?.preparations ?? const <EtatPreparation>[]) {
        if (p.enRetard && !deja.contains(p.cleAction)) {
          ref.read(alertesSonoresProvider).notifier(
                titre: '🌯 ${p.nom} : lot pas encore lancé',
                corps: texteRetard(p),
              );
        }
      }
    });

    final etat = ref.watch(etatMiseEnPlaceProvider(restaurantId)).valueOrNull;
    final preps = etat?.preparations ?? const <EtatPreparation>[];
    if (preps.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [for (final p in preps) _Carte(preparation: p, onOuvrir: onOuvrir)],
    );
  }
}

class _Carte extends StatelessWidget {
  const _Carte({required this.preparation, this.onOuvrir});

  final EtatPreparation preparation;
  final VoidCallback? onOuvrir;

  @override
  Widget build(BuildContext context) {
    final p = preparation;
    final theme = Theme.of(context);
    final couleur = p.enRetard
        ? _orange
        : p.doitRetirer
            ? _rouge
            : p.restants > 0
                ? _vert
                : theme.colorScheme.outline;
    return Card(
      key: ValueKey('carte-mise-en-place-${p.id}'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: couleur, width: p.enRetard || p.doitRetirer ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onOuvrir,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(p.enRetard ? Icons.notification_important : Icons.kebab_dining, color: couleur, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Mise en place ${p.nom.toLowerCase()}',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(
                      texteSuivi(p),
                      key: const ValueKey('suivi-mep-etat'),
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: p.enRetard || p.restants > 0 ? FontWeight.w700 : null,
                        color: p.enRetard ? _orange : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(p.texteBilan, key: const ValueKey('suivi-mep-bilan'), style: theme.textTheme.bodyMedium),
                    if (!p.enRetard && p.lot == null && p.restants == 0 && p.prevision.attendus > 0)
                      Text(texteAttendus(p), style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              if (onOuvrir != null) const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

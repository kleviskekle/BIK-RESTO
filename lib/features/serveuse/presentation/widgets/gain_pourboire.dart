import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/pourboire_providers.dart';
import '../controllers/prise_commande_providers.dart';

const _violetTexte = Color(0xFF6D28D9);
const _violetFond = Color(0xFFF5F3FF);

/// Petite pastille « +15 F » : pourboire que rapporte ce produit à la
/// serveuse connectée (palier du jour et palier par prix compris), selon la
/// part du produit (restaurant ou bière, d'après [activiteId], ou la
/// catégorie du produit [produitId] dans le catalogue). Rien n'est affiché
/// pour les comptes qui n'ont pas de pourboire.
class GainPourboire extends ConsumerWidget {
  const GainPourboire({super.key, required this.prix, this.activiteId, this.produitId});

  final num prix;
  final String? activiteId;
  final String? produitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activite = activiteId ??
        (produitId == null
            ? null
            : ref.watch(produitsProvider.select((e) =>
                e.valueOrNull?.where((p) => p.id == produitId).firstOrNull?.activiteId)));
    final gain = ref.watch(
      pourboireProvider.select((e) => e.valueOrNull?.gainPour(prix, activiteId: activite) ?? 0),
    );
    if (gain <= 0) return const SizedBox.shrink();
    return Tooltip(
      message: 'Votre pourboire pour ce produit',
      child: DecoratedBox(
        decoration: BoxDecoration(color: _violetFond, borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            '+$gain F',
            maxLines: 1,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _violetTexte),
          ),
        ),
      ),
    );
  }
}

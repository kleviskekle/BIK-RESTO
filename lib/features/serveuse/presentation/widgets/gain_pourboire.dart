import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/pourboire_providers.dart';

const _violetTexte = Color(0xFF6D28D9);
const _violetFond = Color(0xFFF5F3FF);

/// Petite pastille « +15 F » : pourboire que rapporte ce produit à la
/// serveuse connectée (palier du jour et palier par prix compris). Rien
/// n'est affiché pour les comptes qui n'ont pas de pourboire.
class GainPourboire extends ConsumerWidget {
  const GainPourboire({super.key, required this.prix});

  final num prix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gain = ref.watch(
      pourboireProvider.select((e) => e.valueOrNull?.gainPour(prix) ?? 0),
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

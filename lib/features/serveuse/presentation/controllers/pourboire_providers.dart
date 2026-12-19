import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../data/repositories/pourboire_repository.dart';
import '../../domain/entities/pourboire.dart';
import 'annonces_pourboire.dart';
import 'prise_commande_providers.dart';
import 'suggestion_providers.dart';

final pourboireRepositoryProvider = Provider<PourboireRepository>(
  (ref) => PourboireRepository(ref.watch(supabaseClientProvider)),
);

/// Solde « Pourboire » de l'employé connecté. Recalculé quand l'état de ses
/// commandes change (un encaissement crédite le pourboire côté serveur) et,
/// par sécurité, toutes les 60 s.
final pourboireProvider = FutureProvider.autoDispose<PourboireSolde>((ref) {
  ref.watch(mesCommandesProvider.select((e) => signatureCommandes(e.valueOrNull)));
  final minuterie = Timer(const Duration(seconds: 60), ref.invalidateSelf);
  ref.onDispose(minuterie.cancel);
  return ref.read(pourboireRepositoryProvider).monPourboire();
});

/// Messages d'encouragement (palier du jour, caps de ventes).
final annoncesPourboireProvider = Provider<AnnoncesPourboire>(
  (ref) => AnnoncesPourboire(ref.watch(sharedPreferencesProvider)),
);

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../data/gamification_repository_impl.dart';
import '../domain/gamification.dart';

final gamificationRepositoryProvider = Provider<GamificationRepository>(
  (ref) => GamificationRepositoryImpl(ref.watch(supabaseClientProvider)),
);

/// Progression des objectifs, actualisée chaque minute tant qu'elle est affichée.
final progressionObjectifsProvider = FutureProvider.autoDispose<ProgressionObjectifs>((ref) async {
  final repo = ref.watch(gamificationRepositoryProvider);
  final resultat = await repo.progression();
  final minuteur = Timer(const Duration(minutes: 1), ref.invalidateSelf);
  ref.onDispose(minuteur.cancel);
  return resultat;
});

final parametresJeuProvider = FutureProvider.autoDispose<ParametresJeu>(
  (ref) => ref.watch(gamificationRepositoryProvider).parametres(),
);

final challengeEquipeProvider = FutureProvider.autoDispose.family<ChallengeEquipe, PeriodeChallenge>(
  (ref, periode) => ref.watch(gamificationRepositoryProvider).challenge(periode),
);

final primesMoisProvider = FutureProvider.autoDispose.family<PrimesMois, String>(
  (ref, mois) => ref.watch(gamificationRepositoryProvider).primes(mois),
);

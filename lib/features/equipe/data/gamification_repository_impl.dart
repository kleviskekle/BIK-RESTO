import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/executer_requete.dart';
import '../../auth/domain/entities/role_employe.dart';
import '../domain/gamification.dart';

/// Appels aux fonctions RPC de la migration 027.
class GamificationRepositoryImpl implements GamificationRepository {
  const GamificationRepositoryImpl(this._client);

  final SupabaseClient _client;

  static int _n(Object? v) => (v as num? ?? 0).round();
  static List<Map<String, dynamic>> _liste(Object? v) =>
      (v as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
  Future<Map<String, dynamic>> _objet(String rpc, [Map<String, dynamic>? params]) async =>
      Map<String, dynamic>.from(await _client.rpc(rpc, params: params) as Map);

  static PrimeProposee _prime(Map<String, dynamic> x) => PrimeProposee(
        utilisateurId: x['utilisateur_id'] as String,
        nom: x['nom'] as String? ?? '?',
        montant: _n(x['montant']),
        motif: x['motif'] as String? ?? '',
      );

  @override
  Future<ProgressionObjectifs> progression() => executerRequete(() async {
        final j = await _objet('progression_objectifs');
        return ProgressionObjectifs(
          objectifJour: _n(j['objectif_jour']),
          objectifSemaine: _n(j['objectif_semaine']),
          primeEquipeJour: _n(j['prime_equipe_jour']),
          caJour: _n(j['ca_jour']),
          caSemaine: _n(j['ca_semaine']),
        );
      });

  @override
  Future<ParametresJeu> parametres() => executerRequete(() async {
        final j = await _objet('lire_parametres_gamification');
        return ParametresJeu(
          objectifJour: _n(j['objectif_jour']),
          objectifSemaine: _n(j['objectif_semaine']),
          primeEquipeJour: _n(j['prime_equipe_jour']),
          activitesChallenge: [
            for (final a in _liste(j['activites_challenge'])) (a['id'] as String, a['nom'] as String? ?? '?'),
          ],
          primeOr: _n(j['prime_or']),
          primeArgent: _n(j['prime_argent']),
          primeBronze: _n(j['prime_bronze']),
          primeCategorie: _n(j['prime_categorie']),
        );
      });

  @override
  Future<void> definirParametres(ParametresJeu p) => executerRequete(() => _client.rpc('definir_parametres_gamification', params: {
        'p_objectif_jour': p.objectifJour,
        'p_objectif_semaine': p.objectifSemaine,
        'p_prime_equipe_jour': p.primeEquipeJour,
        'p_activites': [for (final a in p.activitesChallenge) a.$1],
        'p_prime_or': p.primeOr,
        'p_prime_argent': p.primeArgent,
        'p_prime_bronze': p.primeBronze,
        'p_prime_categorie': p.primeCategorie,
      }));

  @override
  Future<ChallengeEquipe> challenge(PeriodeChallenge periode) => executerRequete(() async {
        final j = await _objet('challenge_equipe', {'p_periode': periode.name});
        return ChallengeEquipe(
          debut: DateTime.parse(j['debut'] as String).toLocal(),
          moiId: j['moi'] as String? ?? '',
          classement: [
            for (final x in _liste(j['classement']))
              PerformanceVendeur(
                id: x['id'] as String,
                nom: x['nom'] as String? ?? '?',
                role: RoleEmploye.depuisBase(x['role'] as String?),
                nbCommandes: _n(x['nb_commandes']),
                ca: _n(x['ca']),
                ventesAdditionnelles: _n(x['ventes_additionnelles']),
                caAdditionnel: _n(x['ca_additionnel']),
              ),
          ],
        );
      });

  @override
  Future<PrimesMois> primes(String mois) => executerRequete(() async {
        final j = await _objet('primes_du_mois', {'p_mois': mois});
        return PrimesMois(
          mois: mois,
          suggestions: [for (final x in _liste(j['suggestions'])) _prime(x)],
          validees: [for (final x in _liste(j['validees'])) _prime(x)],
        );
      });

  @override
  Future<void> validerPrimes(String mois, List<PrimeProposee> primes) =>
      executerRequete(() => _client.rpc('valider_primes', params: {
            'p_mois': mois,
            'p_primes': [
              for (final p in primes) {'utilisateur_id': p.utilisateurId, 'montant': p.montant, 'motif': p.motif},
            ],
          }));
}

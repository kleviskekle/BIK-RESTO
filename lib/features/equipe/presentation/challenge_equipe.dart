import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/failures.dart';
import '../../../core/utils/fcfa.dart';
import '../../manager/presentation/controllers/manager_providers.dart';
import '../domain/gamification.dart';
import 'gamification_providers.dart';

/// « Challenge & Performances Équipe » : classement des vendeurs par ventes
/// additionnelles (semaine / mois), médailles, « Serveuse du mois 🌟 ».
Future<void> ouvrirChallenge(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => const FractionallySizedBox(heightFactor: 0.92, child: ChallengeEquipeVue()),
    );

class ChallengeEquipeVue extends ConsumerStatefulWidget {
  const ChallengeEquipeVue({super.key});

  @override
  ConsumerState<ChallengeEquipeVue> createState() => _ChallengeEquipeVueState();
}

class _ChallengeEquipeVueState extends ConsumerState<ChallengeEquipeVue> {
  PeriodeChallenge _periode = PeriodeChallenge.mois;

  static String _medaille(int rang) => switch (rang) { 1 => '🥇', 2 => '🥈', 3 => '🥉', _ => '' };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final challenge = ref.watch(challengeEquipeProvider(_periode));
    final parametres = ref.watch(parametresJeuProvider).valueOrNull;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text('Challenge & Performances Équipe', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          'Classement aux ventes additionnelles'
          '${parametres == null || parametres.activitesChallenge.isEmpty ? '' : ' (${parametres.activitesChallenge.map((a) => a.$2).join(', ')})'}',
          style: theme.textTheme.bodyMedium?.copyWith(color: couleurs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        SegmentedButton<PeriodeChallenge>(
          showSelectedIcon: false,
          segments: [for (final p in PeriodeChallenge.values) ButtonSegment(value: p, label: Text(p.libelle))],
          selected: {_periode},
          onSelectionChanged: (s) => setState(() => _periode = s.first),
        ),
        const SizedBox(height: 14),
        challenge.when(
          loading: () => const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Text('$e'),
          data: (c) {
            if (c.classement.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Aucune vente sur cette période.', textAlign: TextAlign.center),
              );
            }
            final leader = c.leader;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (leader != null)
                  Container(
                    key: const ValueKey('leader-challenge'),
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: const LinearGradient(colors: [Color(0xFF3B2F06), Color(0xFF1F1A0A)]),
                      border: Border.all(color: const Color(0xFFF5C542)),
                      boxShadow: [BoxShadow(color: const Color(0xFFF5C542).withValues(alpha: 0.35), blurRadius: 18)],
                    ),
                    child: Row(
                      children: [
                        const Text('🌟', style: TextStyle(fontSize: 34)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _periode == PeriodeChallenge.mois ? 'Serveuse du mois' : 'Leader de la semaine',
                                style: const TextStyle(fontSize: 12, letterSpacing: 0.5, color: Color(0xFFF5C542)),
                              ),
                              Text(leader.nom,
                                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white)),
                              Text(
                                '${leader.ventesAdditionnelles} ventes additionnelles · ${Fcfa.formater(leader.ca)}',
                                style: const TextStyle(fontSize: 12, color: Color(0xFFE4E4E7)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                for (var i = 0; i < c.classement.length; i++)
                  _LigneClassement(
                    rang: i + 1,
                    medaille: _medaille(i + 1),
                    perf: c.classement[i],
                    moi: c.classement[i].id == c.moiId,
                    max: c.classement.first.ventesAdditionnelles,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _LigneClassement extends StatelessWidget {
  const _LigneClassement({
    required this.rang,
    required this.medaille,
    required this.perf,
    required this.moi,
    required this.max,
  });

  final int rang;
  final String medaille;
  final PerformanceVendeur perf;
  final bool moi;
  final int max;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: moi ? couleurs.primaryContainer.withValues(alpha: 0.5) : couleurs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: moi ? couleurs.primary : couleurs.outlineVariant),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(
              medaille.isEmpty ? '$rang' : medaille,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: medaille.isEmpty ? 15 : 24, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${perf.nom}${moi ? ' (moi)' : ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  '${perf.ventesAdditionnelles} ventes additionnelles · ${perf.nbCommandes} cmd · ${Fcfa.formater(perf.ca)}',
                  style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant),
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: max <= 0 ? 0 : perf.ventesAdditionnelles / max,
                    minHeight: 4,
                    color: const Color(0xFF0891B2),
                    backgroundColor: couleurs.outlineVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Réglages « Objectifs & challenges » (manager / admin).
Future<void> ouvrirParametresJeu(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _DialogueParametres());

class _DialogueParametres extends ConsumerStatefulWidget {
  const _DialogueParametres();

  @override
  ConsumerState<_DialogueParametres> createState() => _DialogueParametresState();
}

class _DialogueParametresState extends ConsumerState<_DialogueParametres> {
  final _champs = <String, TextEditingController>{};
  Set<String>? _activites;
  bool _envoi = false;
  String? _erreur;

  @override
  void dispose() {
    for (final c in _champs.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _champ(String cle, int valeur) =>
      _champs.putIfAbsent(cle, () => TextEditingController(text: '$valeur'));

  int _lire(String cle) => int.tryParse(_champs[cle]?.text ?? '') ?? 0;

  Future<void> _enregistrer(List<(String, String)> toutes) async {
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      await ref.read(gamificationRepositoryProvider).definirParametres(ParametresJeu(
            objectifJour: _lire('jour'),
            objectifSemaine: _lire('semaine'),
            primeEquipeJour: _lire('equipe'),
            activitesChallenge: [for (final a in toutes) if (_activites!.contains(a.$1)) a],
            primeOr: _lire('or'),
            primeArgent: _lire('argent'),
            primeBronze: _lire('bronze'),
            primeCategorie: _lire('categorie'),
          ));
      ref.invalidate(parametresJeuProvider);
      ref.invalidate(progressionObjectifsProvider);
      if (mounted) Navigator.pop(context);
    } on Failure catch (f) {
      if (mounted) setState(() => _erreur = f.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parametres = ref.watch(parametresJeuProvider);
    final catalogue = ref.watch(catalogueProvider).valueOrNull ?? const [];
    final toutes = [for (final a in catalogue) (a.id, a.nom)];

    Widget montant(String cle, String libelle, int valeur) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            key: ValueKey('param-$cle'),
            controller: _champ(cle, valeur),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: libelle, suffixText: 'FCFA', isDense: true),
          ),
        );

    return AlertDialog(
      title: const Text('Objectifs & challenges'),
      content: SizedBox(
        width: 460,
        child: parametres.when(
          loading: () => const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Text('$e'),
          data: (p) {
            _activites ??= {for (final a in p.activitesChallenge) a.$1};
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  montant('jour', 'Objectif CA du jour', p.objectifJour),
                  montant('semaine', 'Objectif CA de la semaine', p.objectifSemaine),
                  montant('equipe', 'Prime d’équipe si objectif du jour atteint (0 = aucune)', p.primeEquipeJour),
                  const SizedBox(height: 6),
                  const Text('Ventes additionnelles (challenge)', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final a in toutes.isEmpty ? p.activitesChallenge : toutes)
                        FilterChip(
                          label: Text(a.$2),
                          selected: _activites!.contains(a.$1),
                          onSelected: (oui) => setState(() => oui ? _activites!.add(a.$1) : _activites!.remove(a.$1)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text('Primes suggérées du mois', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  montant('or', '🥇 1re aux ventes additionnelles', p.primeOr),
                  montant('argent', '🥈 2e', p.primeArgent),
                  montant('bronze', '🥉 3e', p.primeBronze),
                  montant('categorie', 'Meilleure vente de chaque catégorie challenge', p.primeCategorie),
                  if (_erreur != null) Text(_erreur!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(onPressed: _envoi ? null : () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: _envoi || !parametres.hasValue
              ? null
              : () => _enregistrer(toutes.isEmpty ? parametres.value!.activitesChallenge : toutes),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

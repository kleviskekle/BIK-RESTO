import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/failures.dart';
import '../../../core/utils/fcfa.dart';
import '../domain/gamification.dart';
import 'gamification_providers.dart';

/// Écran de clôture : primes du mois suggérées par BIK (podium des ventes
/// additionnelles, meilleure vente par catégorie), ajustables puis validées.
class SectionPrimes extends ConsumerStatefulWidget {
  const SectionPrimes({super.key, this.maintenant});

  /// Pour les tests ; par défaut l'heure courante.
  final DateTime? maintenant;

  @override
  ConsumerState<SectionPrimes> createState() => _SectionPrimesState();
}

class _SectionPrimesState extends ConsumerState<SectionPrimes> {
  late final DateTime _maintenant = widget.maintenant ?? DateTime.now();
  late String _mois = moisDe(_maintenant);
  final _montants = <int, TextEditingController>{};
  final _retirees = <int>{};
  bool _envoi = false;

  @override
  void dispose() {
    for (final c in _montants.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _changerMois(String m) {
    for (final c in _montants.values) {
      c.dispose();
    }
    _montants.clear();
    _retirees.clear();
    setState(() => _mois = m);
  }

  Future<void> _valider(PrimesMois p) async {
    final messager = ScaffoldMessenger.of(context);
    final retenues = [
      for (var i = 0; i < p.suggestions.length; i++)
        if (!_retirees.contains(i))
          p.suggestions[i].avecMontant(int.tryParse(_montants[i]?.text ?? '') ?? p.suggestions[i].montant),
    ];
    setState(() => _envoi = true);
    try {
      await ref.read(gamificationRepositoryProvider).validerPrimes(_mois, retenues);
      ref.invalidate(primesMoisProvider(_mois));
      messager.showSnackBar(SnackBar(
        content: Text('Primes de $_mois validées · ${Fcfa.formater(retenues.fold(0, (s, x) => s + x.montant))}'),
      ));
    } on Failure catch (f) {
      messager.showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primes = ref.watch(primesMoisProvider(_mois));
    // Erreur (module non installé côté serveur, réseau) : section masquée.
    if (primes.hasError) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final precedent = moisDe(DateTime(_maintenant.year, _maintenant.month - 1));

    return Container(
      key: const ValueKey('section-primes'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: couleurs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF5C542).withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('🏆 Primes du mois (suggestions BIK)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: moisDe(_maintenant), label: const Text('Ce mois')),
              ButtonSegment(value: precedent, label: const Text('Mois précédent')),
            ],
            selected: {_mois},
            onSelectionChanged: (s) => _changerMois(s.first),
          ),
          const SizedBox(height: 10),
          primes.when(
            loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            error: (_, __) => const SizedBox.shrink(),
            data: (p) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (p.suggestions.isEmpty)
                  Text('Aucune prime suggérée pour $_mois (pas de ventes additionnelles).',
                      style: TextStyle(color: couleurs.onSurfaceVariant))
                else
                  for (var i = 0; i < p.suggestions.length; i++)
                    if (!_retirees.contains(i))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p.suggestions[i].nom, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text(p.suggestions[i].motif,
                                      style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant)),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: 110,
                              child: TextField(
                                key: ValueKey('prime-$i'),
                                controller: _montants.putIfAbsent(
                                    i, () => TextEditingController(text: '${p.suggestions[i].montant}')),
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                decoration: const InputDecoration(isDense: true, suffixText: 'F', prefixText: '+ '),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Retirer',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => setState(() => _retirees.add(i)),
                            ),
                          ],
                        ),
                      ),
                if (p.suggestions.isNotEmpty)
                  FilledButton.icon(
                    key: const ValueKey('valider-primes'),
                    onPressed: _envoi ? null : () => _valider(p),
                    icon: const Icon(Icons.verified_outlined),
                    label: Text(p.validees.isEmpty ? 'Valider les primes du mois' : 'Revalider les primes du mois'),
                  ),
                if (p.validees.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Primes validées :', style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant)),
                  for (final v in p.validees)
                    Text('${v.nom} : +${Fcfa.formater(v.montant)} — ${v.motif}', style: const TextStyle(fontSize: 12.5)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

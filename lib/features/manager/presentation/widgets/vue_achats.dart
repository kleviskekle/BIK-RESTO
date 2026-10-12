import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../domain/entities/achats_entities.dart';
import '../../domain/entities/benefices_entities.dart';
import '../../domain/entities/manager_entities.dart';
import '../controllers/manager_providers.dart';

// ---------------------------------------------------------------------------
// State providers
// ---------------------------------------------------------------------------

final _vueAchatsProvider = StateProvider.autoDispose<_Vue>((_) => _Vue.liste);
enum _Vue { liste, classement }

final _filtreProvider =
    StateProvider.autoDispose<_Filtre>((_) => _Filtre.mois);

enum _Filtre {
  aujourdhui('Aujourd\'hui'),
  semaine('Semaine'),
  mois('Ce mois'),
  annee('Cette année');

  const _Filtre(this.label);
  final String label;
}

// Filtre une liste d'achats selon la période sélectionnée.
List<Achat> _appliquerFiltre(List<Achat> tous, _Filtre filtre) {
  final now = DateTime.now();
  final DateTime debut;
  switch (filtre) {
    case _Filtre.aujourdhui:
      debut = DateTime(now.year, now.month, now.day);
    case _Filtre.semaine:
      debut = now.subtract(Duration(days: now.weekday - 1));
      break;
    case _Filtre.mois:
      debut = DateTime(now.year, now.month, 1);
    case _Filtre.annee:
      return tous;
  }
  final debutJour = DateTime(debut.year, debut.month, debut.day);
  return tous.where((a) => !a.acheteLe.isBefore(debutJour)).toList();
}

// ---------------------------------------------------------------------------
// Widget principal
// ---------------------------------------------------------------------------

class VueAchats extends ConsumerWidget {
  const VueAchats({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final achats = ref.watch(achatsAnneeProvider);
    final vue = ref.watch(_vueAchatsProvider);
    final filtre = ref.watch(_filtreProvider);
    final tb = ref.watch(tableauBordProvider);
    final totaux = ref.watch(totauxFinanciersProvider);

    return Column(children: [
      Expanded(
        child: achats.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (tous) {
            final filtres = _appliquerFiltre(tous, filtre);
            final total = filtres.fold<int>(0, (s, a) => s + a.montant);

            return RefreshIndicator(
              onRefresh: () async => ref.invalidate(achatsAnneeProvider),
              child: CustomScrollView(
                slivers: [
                  // ── Carte héroïque ─────────────────────────────────────
                  SliverToBoxAdapter(
                    child: _CarteHeroique(
                      total: total,
                      filtre: filtre,
                      tb: tb.valueOrNull,
                      totaux: totaux.valueOrNull,
                      vue: vue,
                      onVueChange: (v) =>
                          ref.read(_vueAchatsProvider.notifier).state = v,
                      onAjouter: () => _ouvrirFormulaire(context, ref),
                      onActualiser: () => ref.invalidate(achatsAnneeProvider),
                    ),
                  ),

                  // ── Barre de filtres ───────────────────────────────────
                  SliverToBoxAdapter(
                    child: _BarreFiltres(
                      filtre: filtre,
                      onSelect: (f) =>
                          ref.read(_filtreProvider.notifier).state = f,
                    ),
                  ),

                  // ── Contenu ────────────────────────────────────────────
                  if (filtres.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _Vide(filtre: filtre),
                    )
                  else if (vue == _Vue.liste)
                    _SliverListe(achats: filtres)
                  else
                    _SliverClassement(achats: filtres),
                ],
              ),
            );
          },
        ),
      ),
    ]);
  }

  void _ouvrirFormulaire(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _FormulaireAchat(),
    );
  }
}

// ---------------------------------------------------------------------------
// Carte héroïque
// ---------------------------------------------------------------------------

class _CarteHeroique extends StatelessWidget {
  const _CarteHeroique({
    required this.total,
    required this.filtre,
    required this.tb,
    required this.totaux,
    required this.vue,
    required this.onVueChange,
    required this.onAjouter,
    required this.onActualiser,
  });

  final int total;
  final _Filtre filtre;
  final TableauBord? tb;
  final TotauxFinanciers? totaux;
  final _Vue vue;
  final ValueChanged<_Vue> onVueChange;
  final VoidCallback onAjouter;
  final VoidCallback onActualiser;

  @override
  Widget build(BuildContext context) {
    final solde = tb?.soldeEspeces;
    final couleurSolde =
        solde == null ? Neon.gris : (solde >= 0 ? Neon.emeraude : Neon.crimson);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Neon.carteHaute, Neon.carte],
        ),
        border: Border.all(color: Neon.bordure, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Neon.crimson.withValues(alpha: 0.2),
            blurRadius: 32,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Ligne supérieure : label + actions
          Row(children: [
            const Flexible(
              child: Text(
                'DÉPENSES',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Neon.gris,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                ),
              ),
            ),
            const Spacer(),
            // Toggle vue
            _ToggleVue(vue: vue, onVueChange: onVueChange),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: onActualiser,
              child: const Icon(Icons.refresh,
                  size: 18, color: Neon.gris),
            ),
            const SizedBox(width: 12),
            GestureDetector(
              onTap: onAjouter,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Neon.crimson,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.add, size: 14, color: Neon.texte),
                  SizedBox(width: 4),
                  Text('Achat',
                      style: TextStyle(
                          color: Neon.texte,
                          fontSize: 12,
                          fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 12),

          // Montant principal
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Fcfa.formater(total),
              style: const TextStyle(
                color: Neon.texte,
                fontSize: 42,
                fontWeight: FontWeight.w900,
                letterSpacing: -1,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Dépenses — ${filtre.label.toLowerCase()}',
            style: const TextStyle(color: Neon.gris, fontSize: 12),
          ),

          // Solde espèces si disponible
          if (tb != null) ...[
            const SizedBox(height: 14),
            Container(
              height: 1,
              color: Neon.bordure,
            ),
            const SizedBox(height: 12),
            Row(children: [
              const Icon(Icons.account_balance_wallet_outlined,
                  size: 14, color: Neon.gris),
              const SizedBox(width: 6),
              const Text('Caisse espèces',
                  style: TextStyle(color: Neon.gris, fontSize: 11)),
              const Spacer(),
              Text(
                Fcfa.formater(solde!),
                style: TextStyle(
                  color: couleurSolde,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: _PillInfo(
                  label: 'Encaissé',
                  valeur: Fcfa.formater(tb!.especesJour),
                  couleur: Neon.emeraude)),
              const SizedBox(width: 8),
              Expanded(child: _PillInfo(
                  label: 'Achats',
                  valeur: '-${Fcfa.formater(tb!.totalAchatsJour)}',
                  couleur: Neon.ambre)),
            ]),
          ],

          // Solde net (CA - Achats) si disponible
          if (totaux != null) ...[
            const SizedBox(height: 14),
            Container(height: 1, color: Neon.bordure),
            const SizedBox(height: 12),
            const Row(children: [
              Icon(Icons.balance_outlined, size: 14, color: Color(0xFF8B5CF6)),
              SizedBox(width: 6),
              Text(
                'Solde net (CA - Achats)',
                style: TextStyle(
                  color: Color(0xFF8B5CF6),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                ),
              ),
            ]),
            const SizedBox(height: 8),
            _LigneSoldeAchats(
                label: "Aujourd'hui",
                solde: totaux!.soldeJour),
            _LigneSoldeAchats(
                label: 'Ce mois',
                solde: totaux!.soldeMois),
            _LigneSoldeAchats(
                label: "Cette année",
                solde: totaux!.soldeAnnee),
          ],
        ]),
      ),
    );
  }
}

class _LigneSoldeAchats extends StatelessWidget {
  const _LigneSoldeAchats({required this.label, required this.solde});
  final String label;
  final int solde;

  @override
  Widget build(BuildContext context) {
    final couleur = solde > 0
        ? Neon.emeraude
        : solde < 0
            ? Neon.crimson
            : Neon.gris;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: Neon.gris, fontSize: 11),
          ),
        ),
        Text(
          solde < 0
              ? '-${Fcfa.formater(-solde)}'
              : Fcfa.formater(solde),
          style: TextStyle(
            color: couleur,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ]),
    );
  }
}

class _PillInfo extends StatelessWidget {
  const _PillInfo(
      {required this.label, required this.valeur, required this.couleur});
  final String label;
  final String valeur;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: couleur.withValues(alpha: 0.25)),
      ),
      child: RichText(
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        text: TextSpan(
          style: const TextStyle(fontSize: 10),
          children: [
            TextSpan(text: '$label ', style: const TextStyle(color: Neon.gris)),
            TextSpan(
                text: valeur,
                style: TextStyle(
                    color: couleur,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Toggle vue (liste / classement)
// ---------------------------------------------------------------------------

class _ToggleVue extends StatelessWidget {
  const _ToggleVue({required this.vue, required this.onVueChange});
  final _Vue vue;
  final ValueChanged<_Vue> onVueChange;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      decoration: BoxDecoration(
        color: Neon.carte,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Neon.bordure),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _BoutonToggle(
          icone: Icons.list,
          actif: vue == _Vue.liste,
          onTap: () => onVueChange(_Vue.liste),
        ),
        _BoutonToggle(
          icone: Icons.bar_chart,
          actif: vue == _Vue.classement,
          onTap: () => onVueChange(_Vue.classement),
        ),
      ]),
    );
  }
}

class _BoutonToggle extends StatelessWidget {
  const _BoutonToggle(
      {required this.icone, required this.actif, required this.onTap});
  final IconData icone;
  final bool actif;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        height: 28,
        decoration: BoxDecoration(
          color: actif ? Neon.crimson.withValues(alpha: 0.25) : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Icon(icone,
            size: 16,
            color: actif ? Neon.crimson : Neon.gris),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Barre de filtres temporels
// ---------------------------------------------------------------------------

class _BarreFiltres extends StatelessWidget {
  const _BarreFiltres({required this.filtre, required this.onSelect});
  final _Filtre filtre;
  final ValueChanged<_Filtre> onSelect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
      child: Row(
        children: _Filtre.values.map((f) {
          final actif = f == filtre;
          return Expanded(
            child: GestureDetector(
              onTap: () => onSelect(f),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: actif
                      ? Neon.crimson.withValues(alpha: 0.15)
                      : Neon.carte,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: actif
                        ? Neon.crimson.withValues(alpha: 0.55)
                        : Neon.bordure,
                    width: actif ? 1.5 : 1,
                  ),
                ),
                child: Text(
                  f.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: actif ? Neon.crimson : Neon.gris,
                    fontSize: 11,
                    fontWeight:
                        actif ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sliver : liste chronologique groupée
// ---------------------------------------------------------------------------

class _SliverListe extends StatelessWidget {
  const _SliverListe({required this.achats});
  final List<Achat> achats;

  String _entete(DateTime date) {
    final auj = DateTime.now();
    final d = DateTime(date.year, date.month, date.day);
    final a = DateTime(auj.year, auj.month, auj.day);
    if (d == a) return "Aujourd'hui";
    if (d == a.subtract(const Duration(days: 1))) return 'Hier';
    return '${_noMoisCourt[date.month]} ${date.day}, ${date.year}';
  }

  static const _noMoisCourt = [
    '', 'Jan', 'Fév', 'Mar', 'Avr', 'Mai', 'Jun',
    'Jul', 'Aoû', 'Sep', 'Oct', 'Nov', 'Déc'
  ];

  String _heure(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    // Grouper par jour
    final Map<String, List<Achat>> parJour = {};
    for (final a in achats) {
      final cle =
          '${a.acheteLe.year}-${a.acheteLe.month.toString().padLeft(2, '0')}-${a.acheteLe.day.toString().padLeft(2, '0')}';
      parJour.putIfAbsent(cle, () => []).add(a);
    }
    final jours = parJour.keys.toList()..sort((a, b) => b.compareTo(a));

    final items = <Object>[];
    for (final j in jours) {
      items.add(j);
      items.addAll(parJour[j]!);
    }

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
      sliver: SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, i) {
          final item = items[i];
          if (item is String) {
            final date = DateTime.parse(item);
            final total = parJour[item]!.fold<int>(0, (s, a) => s + a.montant);
            return _EntetJour(label: _entete(date), total: total);
          }
          final achat = item as Achat;
          return _CarteMicroAchat(achat: achat, heure: _heure(achat.acheteLe));
        },
      ),
    );
  }
}

class _EntetJour extends StatelessWidget {
  const _EntetJour({required this.label, required this.total});
  final String label;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
      child: Row(children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            color: Neon.gris,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(height: 1, color: Neon.bordure),
        ),
        const SizedBox(width: 10),
        Text(
          Fcfa.formater(total),
          style: const TextStyle(
            color: Neon.gris,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Micro-carte achat (Silicon Valley style)
// ---------------------------------------------------------------------------

// Palette de couleurs pour les badges emoji selon hash
final _paletteBadge = [
  const Color(0xFF10B981), // émeraude
  const Color(0xFF06B6D4), // cyan
  const Color(0xFFF59E0B), // ambre
  const Color(0xFFEF4444), // crimson
  const Color(0xFF8B5CF6), // violet
  const Color(0xFFF97316), // orange
  const Color(0xFF3B82F6), // bleu
  const Color(0xFFEC4899), // rose
];

Color _couleurEmoji(String emoji) {
  if (emoji.isEmpty) return _paletteBadge[0];
  final hash = emoji.runes.fold(0, (h, r) => (h * 31 + r) & 0xFFFFFF);
  return _paletteBadge[hash % _paletteBadge.length];
}

class _CarteMicroAchat extends ConsumerWidget {
  const _CarteMicroAchat({required this.achat, required this.heure});
  final Achat achat;
  final String heure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final couleur = _couleurEmoji(achat.emoji);
    return GestureDetector(
      onLongPress: () => _confirmerSuppression(context, ref),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
        decoration: BoxDecoration(
          color: Neon.carte,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Neon.bordure, width: 1),
        ),
        child: Row(children: [
          // Badge emoji coloré
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: couleur.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: couleur.withValues(alpha: 0.30), width: 1),
            ),
            alignment: Alignment.center,
            child: Text(achat.emoji,
                style: const TextStyle(fontSize: 20)),
          ),
          const SizedBox(width: 12),

          // Nom + note
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  achat.nom,
                  style: const TextStyle(
                    color: Neon.texte,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (achat.note != null && achat.note!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    achat.note!,
                    style: const TextStyle(
                        color: Neon.gris, fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Heure + montant
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                Fcfa.formater(achat.montant),
                style: TextStyle(
                  color: couleur,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                heure,
                style: const TextStyle(
                    color: Neon.gris,
                    fontSize: 10,
                    fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ]),
      ),
    );
  }

  Future<void> _confirmerSuppression(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Supprimer cet achat ?'),
        content: Text('${achat.emoji} ${achat.nom} — ${Fcfa.formater(achat.montant)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await executerAction(context, ref,
          () => ref.read(actionsManagerProvider).supprimerAchat(achat.id));
    }
  }
}

// ---------------------------------------------------------------------------
// Sliver classement par catégorie (Stats)
// ---------------------------------------------------------------------------

class _SliverClassement extends StatelessWidget {
  const _SliverClassement({required this.achats});
  final List<Achat> achats;

  @override
  Widget build(BuildContext context) {
    final Map<String, ({String emoji, int total, int nombre})> parCat = {};
    for (final a in achats) {
      final prev = parCat[a.nom];
      parCat[a.nom] = (
        emoji: a.emoji,
        total: (prev?.total ?? 0) + a.montant,
        nombre: (prev?.nombre ?? 0) + 1,
      );
    }
    final classement = parCat.entries.toList()
      ..sort((a, b) => b.value.total.compareTo(a.value.total));
    final totalGeneral = classement.fold<int>(0, (s, e) => s + e.value.total);

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
      sliver: SliverList.builder(
        itemCount: classement.length,
        itemBuilder: (context, idx) {
          final entry = classement[idx];
          final data = entry.value;
          final pct = totalGeneral > 0
              ? (data.total / totalGeneral * 100).round()
              : 0;
          final fraction =
              totalGeneral > 0 ? data.total / totalGeneral : 0.0;
          final couleur = _couleurEmoji(data.emoji);

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: Neon.carte,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Neon.bordure),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  // Rang
                  Container(
                    width: 24,
                    alignment: Alignment.center,
                    child: Text(
                      '#${idx + 1}',
                      style: TextStyle(
                        color: idx < 3 ? couleur : Neon.gris,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: couleur.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(data.emoji,
                        style: const TextStyle(fontSize: 18)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(entry.key,
                            style: const TextStyle(
                                color: Neon.texte,
                                fontSize: 13,
                                fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis),
                        Text(
                            '${data.nombre} achat${data.nombre > 1 ? 's' : ''}',
                            style: const TextStyle(
                                color: Neon.gris, fontSize: 10)),
                      ],
                    ),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(
                      Fcfa.formater(data.total),
                      style: TextStyle(
                        color: couleur,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text('$pct %',
                        style: TextStyle(
                            color: couleur.withValues(alpha: 0.65),
                            fontSize: 10)),
                  ]),
                ]),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: fraction,
                    minHeight: 4,
                    backgroundColor: Neon.bordure,
                    valueColor: AlwaysStoppedAnimation<Color>(couleur),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// État vide
// ---------------------------------------------------------------------------

class _Vide extends StatelessWidget {
  const _Vide({required this.filtre});
  final _Filtre filtre;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 80),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Neon.carte,
                shape: BoxShape.circle,
                border: Border.all(color: Neon.bordure),
              ),
              child: const Icon(Icons.shopping_bag_outlined,
                  size: 36, color: Neon.gris),
            ),
            const SizedBox(height: 16),
            Text(
              'Aucun achat ${filtre.label.toLowerCase()}',
              style: const TextStyle(color: Neon.texte, fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text(
              'Appuyez sur « Achat » pour enregistrer une dépense.',
              style: TextStyle(color: Neon.gris, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Formulaire : nouvel achat (inchangé fonctionnellement)
// ---------------------------------------------------------------------------

class _FormulaireAchat extends ConsumerStatefulWidget {
  const _FormulaireAchat();

  @override
  ConsumerState<_FormulaireAchat> createState() => _FormulaireAchatState();
}

class _FormulaireAchatState extends ConsumerState<_FormulaireAchat> {
  CategorieAchat? _categorie;
  final _montant = TextEditingController();
  final _note = TextEditingController();
  bool _envoi = false;

  @override
  void dispose() {
    _montant.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _valide => _categorie != null && (int.tryParse(_montant.text) ?? 0) > 0;

  Future<void> _creerCategorie(
      BuildContext context, List<CategorieAchat> existantes) async {
    final nomCtrl = TextEditingController();
    final emojiCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nouvelle catégorie'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: nomCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration:
                const InputDecoration(labelText: 'Nom', hintText: 'ex: Emballages'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: emojiCtrl,
            decoration: const InputDecoration(
                labelText: 'Émoji (optionnel)', hintText: '🛒'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Créer')),
        ],
      ),
    );

    final nom = nomCtrl.text.trim();
    final emoji = emojiCtrl.text.trim();
    nomCtrl.dispose();
    emojiCtrl.dispose();

    if (ok != true || !mounted) return;
    if (nom.length < 2) return;

    if (!mounted) return;
    final nouvelleCat = await executerAction(
      // ignore: use_build_context_synchronously
      context,
      ref,
      () => ref.read(actionsManagerProvider).enregistrerCategorieAchat(
            nom: nom,
            emoji: emoji.isEmpty ? '🛒' : emoji,
          ),
      messageSucces: 'Catégorie « $nom » créée.',
    );

    if (nouvelleCat == true && mounted) {
      final cats = await ref
          .read(categoriesAchatsProvider.future)
          .catchError((_) => existantes);
      if (!mounted) return;
      final cree = cats.where((c) => c.nom == nom).firstOrNull;
      if (cree != null) setState(() => _categorie = cree);
    }
  }

  Future<void> _enregistrer() async {
    if (!_valide) return;
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsManagerProvider).enregistrerAchat(
            categorieId: _categorie!.id,
            montant: int.parse(_montant.text),
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            acheteLe: DateTime.now(),
          ),
      messageSucces:
          'Achat de ${Fcfa.formater(int.parse(_montant.text))} enregistré et débité de la caisse.',
    );
    if (ok && mounted) Navigator.of(context).pop();
    if (mounted) setState(() => _envoi = false);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final categories = ref.watch(categoriesAchatsProvider);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Text('Nouvel achat',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ]),
          const SizedBox(height: 16),
          categories.when(
            loading: () => const SizedBox(
                height: 56,
                child: Center(child: CircularProgressIndicator())),
            error: (e, _) =>
                Text('$e', style: const TextStyle(color: Neon.crimson)),
            data: (cats) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<CategorieAchat>(
                  initialValue: _categorie,
                  decoration: const InputDecoration(labelText: 'Catégorie'),
                  items: [
                    for (final c in cats)
                      DropdownMenuItem(
                        value: c,
                        child: Text('${c.emoji}  ${c.nom}'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _categorie = v),
                ),
                TextButton.icon(
                  onPressed: () => _creerCategorie(context, cats),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Ajouter une catégorie'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _montant,
            decoration: const InputDecoration(
                labelText: 'Montant (FCFA)', suffixText: 'FCFA'),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            decoration:
                const InputDecoration(labelText: 'Note (optionnel)'),
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: (_valide && !_envoi) ? _enregistrer : null,
            icon: _envoi
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check),
            label: const Text('Enregistrer'),
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
          ),
        ],
      ),
    );
  }
}

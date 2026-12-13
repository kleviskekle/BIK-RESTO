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

// Catalogue sélectionné pour filtre (null = tous)
final _filtreCatalogueProvider = StateProvider.autoDispose<String?>((_) => null);

// Terme de recherche (vide = pas de recherche)
final _rechercheProvider = StateProvider.autoDispose<String>((_) => '');

// Normalise une chaîne pour la recherche (minuscules, sans accents)
String _normaliser(String s) {
  const accents = 'àâäéèêëîïôöùûüçÀÂÄÉÈÊËÎÏÔÖÙÛÜÇ';
  const bases   = 'aaaeeeeiioouuucAAAEEEEIIOOUUUC';
  var r = s.toLowerCase();
  for (var i = 0; i < accents.length; i++) {
    r = r.replaceAll(accents[i], bases[i]);
  }
  return r;
}

// Filtre une liste d'achats par terme de recherche.
List<Achat> _appliquerRecherche(List<Achat> achats, String terme) {
  if (terme.trim().isEmpty) return achats;
  final t = _normaliser(terme.trim());
  return achats.where((a) => _normaliser(a.nom).contains(t)).toList();
}

// Filtre une liste d'achats selon la période et le catalogue.
List<Achat> _appliquerFiltre(
    List<Achat> tous, _Filtre filtre, String? catalogueId) {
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
      final dateFiltre = catalogueId == null
          ? tous
          : tous.where((a) => a.catalogueId == catalogueId).toList();
      return dateFiltre;
  }
  final debutJour = DateTime(debut.year, debut.month, debut.day);
  final parDate = tous.where((a) => !a.acheteLe.isBefore(debutJour));
  if (catalogueId == null) return parDate.toList();
  return parDate.where((a) => a.catalogueId == catalogueId).toList();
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
    final filtreCatalogue = ref.watch(_filtreCatalogueProvider);
    final recherche = ref.watch(_rechercheProvider);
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
            final filtres = _appliquerRecherche(
              _appliquerFiltre(tous, filtre, filtreCatalogue),
              recherche,
            );
            final total = filtres.fold<int>(0, (s, a) => s + a.montant);
            final enRecherche = recherche.trim().isNotEmpty;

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
                      onGererCategories: () =>
                          _ouvrirFiltresCatalogues(context, ref),
                      onCorbeille: () =>
                          _ouvrirHistoriqueSuppressions(context, ref),
                    ),
                  ),

                  // ── Barre de recherche ─────────────────────────────────
                  SliverToBoxAdapter(
                    child: _BarreRecherche(
                      valeur: recherche,
                      onChange: (v) =>
                          ref.read(_rechercheProvider.notifier).state = v,
                    ),
                  ),

                  // ── Barre de filtres temporels (masquée en recherche) ──
                  if (!enRecherche)
                    SliverToBoxAdapter(
                      child: _BarreFiltres(
                        filtre: filtre,
                        onSelect: (f) =>
                            ref.read(_filtreProvider.notifier).state = f,
                      ),
                    ),

                  // ── Chips catalogue (masqués en recherche) ─────────────
                  if (!enRecherche)
                    SliverToBoxAdapter(
                      child: _BarreCatalogues(
                        tous: tous,
                        filtreCatalogue: filtreCatalogue,
                        onSelect: (id) =>
                            ref.read(_filtreCatalogueProvider.notifier).state =
                                id,
                      ),
                    ),

                  // ── Bandeau résumé recherche ───────────────────────────
                  if (enRecherche)
                    SliverToBoxAdapter(
                      child: _BandeauRecherche(
                        terme: recherche.trim(),
                        achats: filtres,
                      ),
                    ),

                  // ── Contenu ────────────────────────────────────────────
                  if (filtres.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: enRecherche
                          ? _VideRecherche(terme: recherche.trim())
                          : _Vide(filtre: filtre),
                    )
                  else if (vue == _Vue.liste || enRecherche)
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

  void _ouvrirFiltresCatalogues(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _FiltresCataloguesSheet(),
    );
  }

  void _ouvrirHistoriqueSuppressions(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _HistoriqueSuppressions(),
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
    required this.onGererCategories,
    required this.onCorbeille,
  });

  final int total;
  final _Filtre filtre;
  final TableauBord? tb;
  final TotauxFinanciers? totaux;
  final _Vue vue;
  final ValueChanged<_Vue> onVueChange;
  final VoidCallback onAjouter;
  final VoidCallback onActualiser;
  final VoidCallback onGererCategories;
  final VoidCallback onCorbeille;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 420;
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
          if (compact) ...[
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
              _ToggleVue(vue: vue, onVueChange: onVueChange),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: onActualiser,
                child: const Icon(Icons.refresh, size: 18, color: Neon.gris),
              ),
            ]),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              _boutonCorbeille(onCorbeille),
              const SizedBox(width: 8),
              _boutonCatalogues(onGererCategories),
              const SizedBox(width: 8),
              _boutonAchat(onAjouter),
            ]),
          ] else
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
              _ToggleVue(vue: vue, onVueChange: onVueChange),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: onActualiser,
                child: const Icon(Icons.refresh, size: 18, color: Neon.gris),
              ),
              const SizedBox(width: 8),
              _boutonCorbeille(onCorbeille),
              const SizedBox(width: 8),
              _boutonCatalogues(onGererCategories),
              const SizedBox(width: 8),
              _boutonAchat(onAjouter),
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

  Widget _boutonCorbeille(VoidCallback onPressed) => GestureDetector(
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Neon.carte,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Neon.bordure),
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.delete_outline, size: 13, color: Neon.gris),
            SizedBox(width: 4),
            Text('Corbeille',
                style: TextStyle(
                    color: Neon.gris,
                    fontSize: 11,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Widget _boutonCatalogues(VoidCallback onPressed) => GestureDetector(
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Neon.carte,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Neon.bordure),
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.tune, size: 13, color: Neon.gris),
            SizedBox(width: 4),
            Text('Catalogues',
                style: TextStyle(
                    color: Neon.gris,
                    fontSize: 11,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Widget _boutonAchat(VoidCallback onPressed) => GestureDetector(
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
      );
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
// Chips catalogue (filtre horizontal)
// ---------------------------------------------------------------------------

class _BarreCatalogues extends ConsumerWidget {
  const _BarreCatalogues({
    required this.tous,
    required this.filtreCatalogue,
    required this.onSelect,
  });
  final List<Achat> tous;
  final String? filtreCatalogue;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogues = ref.watch(cataloguesAchatsProvider).valueOrNull ?? [];
    // Ne montrer que les catalogues qui ont au moins un achat dans la période
    final cataloguesActifs = catalogues.where(
      (c) => tous.any((a) => a.catalogueId == c.id),
    ).toList();
    // Ajouter "Non classé" si des achats n'ont pas de catalogue
    final aNonClasse = tous.any((a) => a.catalogueId == null);

    if (cataloguesActifs.isEmpty && !aNonClasse) return const SizedBox.shrink();

    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        children: [
          // Chip "Tous"
          _ChipCatalogue(
            emoji: '📋',
            label: 'Tous',
            actif: filtreCatalogue == null,
            onTap: () => onSelect(null),
          ),
          for (final c in cataloguesActifs) ...[
            const SizedBox(width: 6),
            _ChipCatalogue(
              emoji: c.emoji,
              label: c.nom,
              actif: filtreCatalogue == c.id,
              onTap: () => onSelect(c.id),
            ),
          ],
          if (aNonClasse) ...[
            const SizedBox(width: 6),
            _ChipCatalogue(
              emoji: '❓',
              label: 'Non classé',
              actif: filtreCatalogue == 'non_classe',
              onTap: () => onSelect('non_classe'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChipCatalogue extends StatelessWidget {
  const _ChipCatalogue({
    required this.emoji,
    required this.label,
    required this.actif,
    required this.onTap,
  });
  final String emoji;
  final String label;
  final bool actif;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: actif
              ? Neon.cyan.withValues(alpha: 0.18)
              : Neon.carte,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: actif
                ? Neon.cyan.withValues(alpha: 0.6)
                : Neon.bordure,
            width: actif ? 1.5 : 1,
          ),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(emoji, style: const TextStyle(fontSize: 11)),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: actif ? Neon.cyan : Neon.gris,
              fontSize: 11,
              fontWeight: actif ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ]),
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
// Micro-carte achat
// ---------------------------------------------------------------------------

final _paletteBadge = [
  const Color(0xFF10B981),
  const Color(0xFF06B6D4),
  const Color(0xFFF59E0B),
  const Color(0xFFEF4444),
  const Color(0xFF8B5CF6),
  const Color(0xFFF97316),
  const Color(0xFF3B82F6),
  const Color(0xFFEC4899),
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
    final hasCatalogue = achat.catalogueNom != null;

    return GestureDetector(
      onTap: () => _ouvrirClassement(context, ref),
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

          // Nom + badge catalogue + note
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
                const SizedBox(height: 4),
                // Badge catalogue
                _BadgeCatalogue(
                  emoji: achat.catalogueEmoji ?? '❓',
                  nom: achat.catalogueNom,
                  classifie: hasCatalogue,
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

  void _ouvrirClassement(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ModalCategoriserAchat(achat: achat),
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

// Badge visuel catalogue sur la carte
class _BadgeCatalogue extends StatelessWidget {
  const _BadgeCatalogue({
    required this.emoji,
    required this.nom,
    required this.classifie,
  });
  final String emoji;
  final String? nom;
  final bool classifie;

  @override
  Widget build(BuildContext context) {
    final label = nom ?? 'Non classé';
    final couleur = classifie ? Neon.cyan : Neon.gris;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: couleur.withValues(alpha: 0.22), width: 1),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(emoji, style: const TextStyle(fontSize: 9)),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(
            color: couleur,
            fontSize: 9,
            fontWeight: FontWeight.w600,
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Modal : catégoriser un achat (lier sa catégorie à un catalogue)
// ---------------------------------------------------------------------------

class _ModalCategoriserAchat extends ConsumerStatefulWidget {
  const _ModalCategoriserAchat({required this.achat});
  final Achat achat;

  @override
  ConsumerState<_ModalCategoriserAchat> createState() =>
      _ModalCategoriserAchatState();
}

class _ModalCategoriserAchatState
    extends ConsumerState<_ModalCategoriserAchat> {
  String? _catalogueId;
  bool _envoi = false;

  @override
  void initState() {
    super.initState();
    _catalogueId = widget.achat.catalogueId;
  }

  Future<void> _enregistrer() async {
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsManagerProvider).lierCategorieAuCatalogue(
            categorieId: widget.achat.categorieId,
            catalogueId: _catalogueId,
          ),
      messageSucces: _catalogueId == null
          ? 'Liaison retirée.'
          : 'Catégorie liée au catalogue.',
    );
    if (ok && mounted) Navigator.of(context).pop();
    if (mounted) setState(() => _envoi = false);
  }

  @override
  Widget build(BuildContext context) {
    final catalogues = ref.watch(cataloguesAchatsProvider);
    final achat = widget.achat;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Text('Catégoriser cet achat',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ]),
          const SizedBox(height: 4),
          // Info achat
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Neon.carte,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Neon.bordure),
            ),
            child: Row(children: [
              Text(achat.emoji, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(achat.nom,
                        style: const TextStyle(
                            color: Neon.texte,
                            fontSize: 13,
                            fontWeight: FontWeight.w600)),
                    Text(
                      'Catégorie : ${achat.nom}',
                      style: const TextStyle(color: Neon.gris, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Text(
                Fcfa.formater(achat.montant),
                style: const TextStyle(
                    color: Neon.ambre,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ]),
          ),
          const SizedBox(height: 16),

          // Sélection catalogue
          catalogues.when(
            loading: () => const SizedBox(
                height: 56,
                child: Center(child: CircularProgressIndicator())),
            error: (e, _) =>
                Text('$e', style: const TextStyle(color: Neon.crimson)),
            data: (cats) => DropdownButtonFormField<String?>(
              key: ValueKey(_catalogueId),
              initialValue: _catalogueId,
              decoration: const InputDecoration(
                labelText: 'Catalogue / Rayon',
                prefixIcon: Icon(Icons.category_outlined, size: 18),
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('— Non classé'),
                ),
                for (final c in cats)
                  DropdownMenuItem<String?>(
                    value: c.id,
                    child: Text('${c.emoji}  ${c.nom}'),
                  ),
              ],
              onChanged: (v) => setState(() => _catalogueId = v),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _envoi ? null : _enregistrer,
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

// ---------------------------------------------------------------------------
// Sliver classement par catalogue (Stats)
// ---------------------------------------------------------------------------

class _SliverClassement extends StatelessWidget {
  const _SliverClassement({required this.achats});
  final List<Achat> achats;

  @override
  Widget build(BuildContext context) {
    // Grouper par catalogue d'abord
    final Map<String, ({String emoji, String? catalogueId, int total, int nombre})>
        parCatalogue = {};
    for (final a in achats) {
      final cle = a.catalogueId ?? '__non_classe__';
      final prev = parCatalogue[cle];
      parCatalogue[cle] = (
        emoji: a.catalogueEmoji ?? '❓',
        catalogueId: a.catalogueId,
        total: (prev?.total ?? 0) + a.montant,
        nombre: (prev?.nombre ?? 0) + 1,
      );
    }

    // Grouper par article (catégorie)
    final Map<String, ({String emoji, int total, int nombre})> parArticle = {};
    for (final a in achats) {
      final prev = parArticle[a.nom];
      parArticle[a.nom] = (
        emoji: a.emoji,
        total: (prev?.total ?? 0) + a.montant,
        nombre: (prev?.nombre ?? 0) + 1,
      );
    }

    final catalogueList = parCatalogue.entries.toList()
      ..sort((a, b) => b.value.total.compareTo(a.value.total));
    final articleList = parArticle.entries.toList()
      ..sort((a, b) => b.value.total.compareTo(a.value.total));
    final totalGeneral = articleList.fold<int>(0, (s, e) => s + e.value.total);

    // Mapping catalogue_id → nom pour l'affichage
    final Map<String, String> catalogueNoms = {};
    for (final a in achats) {
      if (a.catalogueId != null && a.catalogueNom != null) {
        catalogueNoms[a.catalogueId!] = a.catalogueNom!;
      }
    }

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
      sliver: SliverList(
        delegate: SliverChildListDelegate([
          // ── Section catalogues ──
          if (catalogueList.isNotEmpty) ...[
            const _SectionTitre(label: 'PAR CATALOGUE'),
            for (final entry in catalogueList) ...[
              _CarteClassement(
                rang: catalogueList.indexOf(entry),
                emoji: entry.value.emoji,
                nom: entry.key == '__non_classe__'
                    ? 'Non classé'
                    : (catalogueNoms[entry.key] ?? entry.key),
                total: entry.value.total,
                nombre: entry.value.nombre,
                totalGeneral: totalGeneral,
                isSpecial: entry.key == '__non_classe__',
              ),
            ],
            const SizedBox(height: 12),
          ],

          // ── Section articles ──
          const _SectionTitre(label: 'PAR ARTICLE'),
          for (int idx = 0; idx < articleList.length; idx++)
            _CarteClassement(
              rang: idx,
              emoji: articleList[idx].value.emoji,
              nom: articleList[idx].key,
              total: articleList[idx].value.total,
              nombre: articleList[idx].value.nombre,
              totalGeneral: totalGeneral,
              isSpecial: false,
            ),
        ]),
      ),
    );
  }
}

class _SectionTitre extends StatelessWidget {
  const _SectionTitre({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
      child: Row(children: [
        Text(
          label,
          style: const TextStyle(
            color: Neon.gris,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: Container(height: 1, color: Neon.bordure)),
      ]),
    );
  }
}

class _CarteClassement extends StatelessWidget {
  const _CarteClassement({
    required this.rang,
    required this.emoji,
    required this.nom,
    required this.total,
    required this.nombre,
    required this.totalGeneral,
    required this.isSpecial,
  });
  final int rang;
  final String emoji;
  final String nom;
  final int total;
  final int nombre;
  final int totalGeneral;
  final bool isSpecial;

  @override
  Widget build(BuildContext context) {
    final pct = totalGeneral > 0 ? (total / totalGeneral * 100).round() : 0;
    final fraction = totalGeneral > 0 ? total / totalGeneral : 0.0;
    final couleur = isSpecial ? Neon.gris : _couleurEmoji(emoji);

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
            Container(
              width: 24,
              alignment: Alignment.center,
              child: Text(
                '#${rang + 1}',
                style: TextStyle(
                  color: rang < 3 ? couleur : Neon.gris,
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
              child: Text(emoji, style: const TextStyle(fontSize: 18)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nom,
                      style: const TextStyle(
                          color: Neon.texte,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                  Text(
                      '$nombre achat${nombre > 1 ? 's' : ''}',
                      style: const TextStyle(
                          color: Neon.gris, fontSize: 10)),
                ],
              ),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(
                Fcfa.formater(total),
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
// Barre de recherche
// ---------------------------------------------------------------------------

class _BarreRecherche extends StatefulWidget {
  const _BarreRecherche({required this.valeur, required this.onChange});
  final String valeur;
  final ValueChanged<String> onChange;

  @override
  State<_BarreRecherche> createState() => _BarreRechercheState();
}

class _BarreRechercheState extends State<_BarreRecherche> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.valeur);
  }

  @override
  void didUpdateWidget(_BarreRecherche old) {
    super.didUpdateWidget(old);
    if (widget.valeur != _ctrl.text) {
      _ctrl.text = widget.valeur;
      _ctrl.selection = TextSelection.collapsed(offset: _ctrl.text.length);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: TextField(
        controller: _ctrl,
        onChanged: widget.onChange,
        style: const TextStyle(color: Neon.texte, fontSize: 14),
        decoration: InputDecoration(
          hintText: 'Rechercher un article…',
          hintStyle: const TextStyle(color: Neon.gris, fontSize: 14),
          prefixIcon: const Icon(Icons.search, color: Neon.gris, size: 20),
          suffixIcon: widget.valeur.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close, color: Neon.gris, size: 18),
                  onPressed: () {
                    _ctrl.clear();
                    widget.onChange('');
                  },
                )
              : null,
          filled: true,
          fillColor: Neon.carte,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Neon.bordure),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Neon.cyan, width: 1.5),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bandeau résumé de recherche
// ---------------------------------------------------------------------------

class _BandeauRecherche extends StatelessWidget {
  const _BandeauRecherche({required this.terme, required this.achats});
  final String terme;
  final List<Achat> achats;

  @override
  Widget build(BuildContext context) {
    final total = achats.fold<int>(0, (s, a) => s + a.montant);
    final count = achats.length;

    // Regroupement par catalogue
    final Map<String, _StatCat> parCat = {};
    for (final a in achats) {
      final key = a.catalogueId ?? '__sans__';
      final label = a.catalogueNom ?? 'Sans catalogue';
      final emoji = a.catalogueEmoji ?? '📦';
      final stat = parCat.putIfAbsent(key, () => _StatCat(label, emoji));
      stat.total += a.montant;
      stat.count++;
    }
    final cats = parCat.values.toList()
      ..sort((a, b) => b.total.compareTo(a.total));

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Neon.cyan.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.search, color: Neon.cyan, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: RichText(
                text: TextSpan(children: [
                  const TextSpan(
                    text: 'Résultats pour ',
                    style: TextStyle(color: Neon.gris, fontSize: 12),
                  ),
                  TextSpan(
                    text: '"$terme"',
                    style: const TextStyle(
                        color: Neon.cyan, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Text(
              Fcfa.formater(total),
              style: const TextStyle(
                  color: Neon.texte, fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(width: 8),
            Text(
              '($count achat${count > 1 ? 's' : ''})',
              style: const TextStyle(color: Neon.gris, fontSize: 12),
            ),
          ]),
          if (cats.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: cats.map((c) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Neon.carte,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Neon.bordure),
                  ),
                  child: Text(
                    '${c.emoji} ${c.nom}  ${Fcfa.formater(c.total)}',
                    style: const TextStyle(color: Neon.texte, fontSize: 11),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatCat {
  _StatCat(this.nom, this.emoji);
  final String nom;
  final String emoji;
  int total = 0;
  int count = 0;
}

// ---------------------------------------------------------------------------
// Écran vide en mode recherche
// ---------------------------------------------------------------------------

class _VideRecherche extends StatelessWidget {
  const _VideRecherche({required this.terme});
  final String terme;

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
              child: const Icon(Icons.search_off, size: 36, color: Neon.gris),
            ),
            const SizedBox(height: 16),
            Text(
              'Aucun résultat pour "$terme"',
              style: const TextStyle(
                  color: Neon.texte, fontSize: 16, fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            const Text(
              'Vérifiez l\'orthographe ou essayez un autre mot-clé.',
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
// Formulaire : nouvel achat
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
                  key: ValueKey(_categorie),
                  initialValue: _categorie,
                  decoration: const InputDecoration(labelText: 'Catégorie'),
                  items: [
                    for (final c in cats)
                      DropdownMenuItem(
                        value: c,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${c.emoji}  ${c.nom}'),
                            if (c.catalogueNom != null) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Neon.cyan.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  c.catalogueNom!,
                                  style: const TextStyle(
                                      color: Neon.cyan, fontSize: 10),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _categorie = v),
                ),
                Row(children: [
                  TextButton.icon(
                    onPressed: () => _creerCategorie(context, cats),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Nouvelle catégorie'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                  ),
                ]),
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

// ---------------------------------------------------------------------------
// Sheet : Historique des suppressions d'achats
// ---------------------------------------------------------------------------

class _HistoriqueSuppressions extends ConsumerWidget {
  const _HistoriqueSuppressions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(suppressionsAchatsProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, scrollCtrl) => Column(
        children: [
          // Poignée
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Neon.bordure,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          // En-tête
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
            child: Row(children: [
              const Icon(Icons.delete_outline, size: 20, color: Neon.gris),
              const SizedBox(width: 8),
              const Text(
                'Corbeille',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              if (async.valueOrNull != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Neon.carte,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${async.valueOrNull!.length}',
                    style: const TextStyle(color: Neon.gris, fontSize: 12),
                  ),
                ),
              ],
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ]),
          ),
          const Divider(height: 1, color: Neon.bordure),
          // Contenu
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (suppressions) {
                if (suppressions.isEmpty) {
                  return const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.delete_outline, size: 48, color: Neon.gris),
                        SizedBox(height: 12),
                        Text(
                          'Aucun achat supprimé',
                          style: TextStyle(color: Neon.texte, fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'L\'historique des suppressions apparaîtra ici.',
                          style: TextStyle(color: Neon.gris, fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  );
                }
                // Regrouper par date de suppression
                final groupes = _grouperParDate(suppressions);
                return ListView.builder(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: groupes.length,
                  itemBuilder: (_, i) {
                    final groupe = groupes[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 12, 0, 6),
                          child: Text(
                            groupe.label,
                            style: const TextStyle(
                              color: Neon.gris,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                        ...groupe.items.map((s) => _CarteSuppressionAchat(s: s)),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<_GroupeDate> _grouperParDate(List<SuppressionAchat> suppressions) {
    final maintenant = DateTime.now();
    final aujourdhui = DateTime(maintenant.year, maintenant.month, maintenant.day);
    final hier = aujourdhui.subtract(const Duration(days: 1));
    final semainePrecedente = aujourdhui.subtract(const Duration(days: 7));

    final Map<String, _GroupeDate> groupes = {};

    for (final s in suppressions) {
      final jour = DateTime(
          s.supprimeLe.year, s.supprimeLe.month, s.supprimeLe.day);
      final String label;
      if (jour == aujourdhui) {
        label = 'AUJOURD\'HUI';
      } else if (jour == hier) {
        label = 'HIER';
      } else if (jour.isAfter(semainePrecedente)) {
        const jours = ['LUN', 'MAR', 'MER', 'JEU', 'VEN', 'SAM', 'DIM'];
        label = jours[jour.weekday - 1];
      } else {
        label =
            '${jour.day.toString().padLeft(2, '0')}/${jour.month.toString().padLeft(2, '0')}/${jour.year}';
      }
      groupes.putIfAbsent(label, () => _GroupeDate(label)).items.add(s);
    }

    return groupes.values.toList();
  }
}

class _GroupeDate {
  _GroupeDate(this.label);
  final String label;
  final List<SuppressionAchat> items = [];
}

class _CarteSuppressionAchat extends StatelessWidget {
  const _CarteSuppressionAchat({required this.s});
  final SuppressionAchat s;

  @override
  Widget build(BuildContext context) {
    final heureSuppression =
        '${s.supprimeLe.hour.toString().padLeft(2, '0')}:${s.supprimeLe.minute.toString().padLeft(2, '0')}';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      decoration: BoxDecoration(
        color: Neon.carte,
        borderRadius: BorderRadius.circular(14),
        border: const Border(
          left: BorderSide(color: Neon.crimson, width: 3),
          top: BorderSide(color: Neon.bordure),
          right: BorderSide(color: Neon.bordure),
          bottom: BorderSide(color: Neon.bordure),
        ),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Emoji
        Text(s.emoji, style: const TextStyle(fontSize: 22)),
        const SizedBox(width: 10),
        // Infos
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(
                    s.nom,
                    style: const TextStyle(
                        color: Neon.texte,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  Fcfa.formater(s.montant),
                  style: const TextStyle(
                      color: Neon.crimson,
                      fontSize: 13,
                      fontWeight: FontWeight.w700),
                ),
              ]),
              const SizedBox(height: 3),
              Row(children: [
                Text(
                  s.categorieNom,
                  style: const TextStyle(color: Neon.gris, fontSize: 11),
                ),
                if (s.catalogueNom != null) ...[
                  const Text(' · ',
                      style: TextStyle(color: Neon.gris, fontSize: 11)),
                  Text(
                    '${s.catalogueEmoji ?? ''} ${s.catalogueNom!}',
                    style: const TextStyle(color: Neon.gris, fontSize: 11),
                  ),
                ],
              ]),
              const SizedBox(height: 4),
              Row(children: [
                const Icon(Icons.access_time, size: 11, color: Neon.gris),
                const SizedBox(width: 3),
                Text(
                  'Supprimé à $heureSuppression par ${s.supprimeParNom}',
                  style: const TextStyle(color: Neon.gris, fontSize: 10),
                ),
              ]),
              if (s.note != null) ...[
                const SizedBox(height: 2),
                Text(
                  s.note!,
                  style: const TextStyle(
                      color: Neon.gris,
                      fontSize: 10,
                      fontStyle: FontStyle.italic),
                ),
              ],
            ],
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Sheet : Filtres catalogues + liaison des catégories
// ---------------------------------------------------------------------------

class _FiltresCataloguesSheet extends ConsumerWidget {
  const _FiltresCataloguesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogues = ref.watch(cataloguesAchatsProvider).valueOrNull ?? [];
    final categories = ref.watch(categoriesAchatsProvider).valueOrNull ?? [];
    final filtreCatalogue = ref.watch(_filtreCatalogueProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, scrollCtrl) => Column(
        children: [
          // Poignée
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Neon.bordure,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          // En-tête
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
            child: Row(children: [
              const Text(
                'Catalogues',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                // ── FILTRE ─────────────────────────────────────────────
                const Text(
                  'FILTRER PAR CATALOGUE',
                  style: TextStyle(
                    color: Neon.gris,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ChipCatalogue(
                      emoji: '📋',
                      label: 'Tous',
                      actif: filtreCatalogue == null,
                      onTap: () {
                        ref.read(_filtreCatalogueProvider.notifier).state =
                            null;
                        Navigator.pop(context);
                      },
                    ),
                    for (final c in catalogues)
                      _ChipCatalogue(
                        emoji: c.emoji,
                        label: c.nom,
                        actif: filtreCatalogue == c.id,
                        onTap: () {
                          ref.read(_filtreCatalogueProvider.notifier).state =
                              c.id;
                          Navigator.pop(context);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(children: [
                  TextButton.icon(
                    onPressed: () => _creerCatalogue(context, ref),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Nouveau catalogue'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => const _GestionCategoriesSheet(),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Renommer'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: Neon.gris,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                  ),
                ]),

                const SizedBox(height: 20),
                // ── LIAISON CATÉGORIES ─────────────────────────────────
                const Text(
                  'LIER LES CATÉGORIES',
                  style: TextStyle(
                    color: Neon.gris,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Associez chaque catégorie d\'achat à un catalogue pour calculer la marge par rayon.',
                  style: TextStyle(color: Neon.gris, fontSize: 11),
                ),
                const SizedBox(height: 12),
                for (final cat in categories)
                  _LigneLiaisonCategorie(
                    categorie: cat,
                    catalogues: catalogues,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _creerCatalogue(BuildContext context, WidgetRef ref) async {
    final nomCtrl = TextEditingController();
    final emojiCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nouveau catalogue'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: nomCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration:
                const InputDecoration(labelText: 'Nom', hintText: 'ex: Épicerie'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: emojiCtrl,
            decoration:
                const InputDecoration(labelText: 'Émoji', hintText: '🛒'),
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

    if (ok != true || !context.mounted) return;
    if (nom.length < 2) return;

    await executerAction(
      // ignore: use_build_context_synchronously
      context,
      ref,
      () => ref.read(actionsManagerProvider).enregistrerCatalogueAchat(
            nom: nom,
            emoji: emoji.isEmpty ? '📦' : emoji,
          ),
      messageSucces: 'Catalogue « $nom » créé.',
    );
  }
}

// Ligne liaison catégorie → catalogue
class _LigneLiaisonCategorie extends ConsumerStatefulWidget {
  const _LigneLiaisonCategorie({
    required this.categorie,
    required this.catalogues,
  });
  final CategorieAchat categorie;
  final List<CatalogueAchat> catalogues;

  @override
  ConsumerState<_LigneLiaisonCategorie> createState() =>
      _LigneLiaisonCategorieState();
}

class _LigneLiaisonCategorieState
    extends ConsumerState<_LigneLiaisonCategorie> {
  bool _envoi = false;

  Future<void> _changer(String? catalogueId) async {
    setState(() => _envoi = true);
    await executerAction(
      context,
      ref,
      () => ref.read(actionsManagerProvider).lierCategorieAuCatalogue(
            categorieId: widget.categorie.id,
            catalogueId: catalogueId,
          ),
    );
    if (mounted) setState(() => _envoi = false);
  }

  @override
  Widget build(BuildContext context) {
    final cat = widget.categorie;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Neon.carte,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Neon.bordure),
      ),
      child: Row(children: [
        Text(cat.emoji, style: const TextStyle(fontSize: 18)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            cat.nom,
            style: const TextStyle(
                color: Neon.texte, fontSize: 13, fontWeight: FontWeight.w500),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        if (_envoi)
          const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2))
        else
          DropdownButton<String?>(
            value: cat.catalogueId,
            underline: const SizedBox.shrink(),
            isDense: true,
            hint: const Text(
              'Non classé',
              style: TextStyle(color: Neon.gris, fontSize: 11),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('— Non classé',
                    style: TextStyle(color: Neon.gris, fontSize: 12)),
              ),
              for (final c in widget.catalogues)
                DropdownMenuItem<String?>(
                  value: c.id,
                  child: Text('${c.emoji} ${c.nom}',
                      style: const TextStyle(fontSize: 12)),
                ),
            ],
            onChanged: (v) => _changer(v),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Sheet de gestion des catégories : renommer / modifier l'émoji
// ---------------------------------------------------------------------------

class _GestionCategoriesSheet extends ConsumerWidget {
  const _GestionCategoriesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = ref.watch(categoriesAchatsProvider).valueOrNull ?? [];

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Neon.bordure,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
            child: Row(children: [
              const Text(
                'Catégories',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: scrollCtrl,
              itemCount: cats.length,
              itemBuilder: (_, i) {
                final cat = cats[i];
                return ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Neon.carte,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Neon.bordure),
                    ),
                    alignment: Alignment.center,
                    child: Text(cat.emoji, style: const TextStyle(fontSize: 20)),
                  ),
                  title: Text(
                    cat.nom,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                  subtitle: cat.catalogueNom != null
                      ? Text('${cat.catalogueEmoji ?? ''} ${cat.catalogueNom!}',
                          style: const TextStyle(
                              color: Neon.cyan, fontSize: 11))
                      : const Text('Non classé',
                          style: TextStyle(color: Neon.gris, fontSize: 11)),
                  trailing: IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 18, color: Neon.gris),
                    tooltip: 'Renommer',
                    onPressed: () => _renommer(context, ref, cat),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _renommer(
      BuildContext context, WidgetRef ref, CategorieAchat cat) async {
    final nomCtrl = TextEditingController(text: cat.nom);
    final emojiCtrl = TextEditingController(text: cat.emoji);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Modifier la catégorie'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: emojiCtrl,
            decoration: const InputDecoration(labelText: 'Émoji'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: nomCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nom'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Enregistrer')),
        ],
      ),
    );

    final nom = nomCtrl.text.trim();
    final emoji = emojiCtrl.text.trim();
    nomCtrl.dispose();
    emojiCtrl.dispose();

    if (ok != true || !context.mounted) return;
    if (nom.length < 2) return;
    if (nom == cat.nom && emoji == cat.emoji) return;

    await executerAction(
      // ignore: use_build_context_synchronously
      context,
      ref,
      () => ref.read(actionsManagerProvider).modifierCategorieAchat(
            id: cat.id,
            nom: nom,
            emoji: emoji.isEmpty ? cat.emoji : emoji,
          ),
      messageSucces: 'Catégorie mise à jour.',
    );
  }
}

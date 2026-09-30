import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/benefices_entities.dart';
import '../controllers/manager_providers.dart';

class VueBenefices extends ConsumerWidget {
  const VueBenefices({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () => ref.refresh(analyseBeneficesProvider.future),
      child: const _ContenuBenefices(),
    );
  }
}

// ---------------------------------------------------------------------------
// Corps principal
// ---------------------------------------------------------------------------

class _ContenuBenefices extends ConsumerStatefulWidget {
  const _ContenuBenefices();

  @override
  ConsumerState<_ContenuBenefices> createState() => _ContenuBeneficesState();
}

class _ContenuBeneficesState extends ConsumerState<_ContenuBenefices>
    with SingleTickerProviderStateMixin {
  late final _onglets = TabController(length: 2, vsync: this);

  @override
  void dispose() {
    _onglets.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final analyse = ref.watch(analyseBeneficesProvider);
    final periode = ref.watch(periodeBeneficesProvider);
    final categorie = ref.watch(categorieBeneficesProvider);

    return analyse.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ListView(children: [
        Padding(padding: const EdgeInsets.all(32), child: Text('$e', textAlign: TextAlign.center)),
      ]),
      data: (data) {
        final categories = data.categories;
        final produits = data.produitsParCategorie(categorie);

        return CustomScrollView(
          slivers: [
            // ── Barre de filtres temporels ──────────────────────────────
            SliverToBoxAdapter(
              child: _BarrePeriodes(
                periode: periode,
                onChange: (p) {
                  ref.read(periodeBeneficesProvider.notifier).state = p;
                  ref.read(categorieBeneficesProvider.notifier).state = null;
                },
              ),
            ),

            // ── Filtre catégorie ────────────────────────────────────────
            if (categories.isNotEmpty)
              SliverToBoxAdapter(
                child: _BarreCategories(
                  categories: categories,
                  selectionnee: categorie,
                  onSelect: (c) =>
                      ref.read(categorieBeneficesProvider.notifier).state = c,
                ),
              ),

            // ── KPI résumé de la période ────────────────────────────────
            SliverToBoxAdapter(child: _CarteResume(resume: data.resume, periode: periode)),

            // ── Avertissement prix_achat manquant ───────────────────────
            if (data.resume.aucunPrixAchat)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: _BandeauAvertissement(
                    message:
                        "Aucun prix d'achat saisi dans le catalogue. "
                        "Les bénéfices ne peuvent pas être calculés.",
                  ),
                ),
              ),

            // ── Onglets Produit / Catégorie ─────────────────────────────
            SliverToBoxAdapter(
              child: TabBar(
                controller: _onglets,
                tabs: const [
                  Tab(text: 'Par produit'),
                  Tab(text: 'Par catégorie'),
                ],
              ),
            ),

            // ── Contenu onglets ─────────────────────────────────────────
            SliverFillRemaining(
              child: TabBarView(
                controller: _onglets,
                children: [
                  _ListeProduits(produits: produits, caTotal: data.resume.caTotal),
                  _ListeCategories(
                    categories: data.parCategorie,
                    caTotal: data.resume.caTotal,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Barre filtre temporel
// ---------------------------------------------------------------------------

class _BarrePeriodes extends StatelessWidget {
  const _BarrePeriodes({required this.periode, required this.onChange});
  final PeriodeBenefices periode;
  final ValueChanged<PeriodeBenefices> onChange;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        children: [
          for (final p in PeriodeBenefices.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(p.libelle),
                selected: periode == p,
                showCheckmark: false,
                selectedColor: Neon.cyan.withValues(alpha: 0.20),
                side: periode == p
                    ? const BorderSide(color: Neon.cyan)
                    : null,
                onSelected: (_) => onChange(p),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Barre filtre catégorie
// ---------------------------------------------------------------------------

class _BarreCategories extends StatelessWidget {
  const _BarreCategories(
      {required this.categories, required this.selectionnee, required this.onSelect});
  final List<String> categories;
  final String? selectionnee;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: const Text('Toutes'),
              selected: selectionnee == null,
              showCheckmark: false,
              onSelected: (_) => onSelect(null),
            ),
          ),
          for (final c in categories)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(c),
                selected: selectionnee == c,
                showCheckmark: false,
                onSelected: (_) => onSelect(selectionnee == c ? null : c),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Carte KPI résumé de la période sélectionnée
// ---------------------------------------------------------------------------

class _CarteResume extends StatelessWidget {
  const _CarteResume({required this.resume, required this.periode});
  final ResumeBenefices resume;
  final PeriodeBenefices periode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final benefice = resume.beneficeTotal;
    final couleurB =
        benefice > 0 ? Neon.emeraude : benefice < 0 ? Neon.crimson : Neon.gris;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Container(
        decoration: BoxDecoration(
          color: Neon.carteHaute,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Neon.bordure),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              periode.libelle,
              style: const TextStyle(color: Neon.gris, fontSize: 11, letterSpacing: 0.6),
            ),
            const SizedBox(height: 4),
            Text(
              Fcfa.formater(benefice),
              style: theme.textTheme.headlineMedium?.copyWith(
                color: couleurB,
                fontWeight: FontWeight.w900,
                fontSize: 32,
              ),
            ),
            const Text(
              'Bénéfice net',
              style: TextStyle(color: Neon.gris, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Row(children: [
              _MiniKpi(
                  label: 'CA total',
                  valeur: Fcfa.formater(resume.caTotal),
                  couleur: Neon.cyan),
              _MiniKpi(
                  label: 'Coût imputé',
                  valeur: Fcfa.formater(resume.coutTotal),
                  couleur: Neon.ambre),
              _MiniKpi(
                  label: 'Marge moy.',
                  valeur: '${resume.margeMoyenne} %',
                  couleur: couleurB),
            ]),
          ],
        ),
      ),
    );
  }
}

class _MiniKpi extends StatelessWidget {
  const _MiniKpi({required this.label, required this.valeur, required this.couleur});
  final String label;
  final String valeur;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(valeur,
              style: TextStyle(
                  color: couleur, fontWeight: FontWeight.w700, fontSize: 13)),
          Text(label, style: const TextStyle(color: Neon.gris, fontSize: 11)),
        ]),
      );
}

// ---------------------------------------------------------------------------
// Bandeau avertissement
// ---------------------------------------------------------------------------

class _BandeauAvertissement extends StatelessWidget {
  const _BandeauAvertissement({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Neon.ambre.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Neon.ambre.withValues(alpha: 0.35)),
        ),
        child: Row(children: [
          const Icon(Icons.warning_amber_outlined, color: Neon.ambre, size: 16),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: const TextStyle(color: Neon.ambre, fontSize: 12))),
        ]),
      );
}

// ---------------------------------------------------------------------------
// Liste par produit
// ---------------------------------------------------------------------------

class _ListeProduits extends StatelessWidget {
  const _ListeProduits({required this.produits, required this.caTotal});
  final List<BeneficeProduit> produits;
  final int caTotal;

  @override
  Widget build(BuildContext context) {
    if (produits.isEmpty) {
      return const Center(child: Text('Aucune vente sur cette période.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: produits.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 8),
      itemBuilder: (ctx, i) => _LigneProduit(
        produit: produits[i],
        rang: i + 1,
        caTotal: caTotal,
      ),
    );
  }
}

class _LigneProduit extends StatelessWidget {
  const _LigneProduit(
      {required this.produit, required this.rang, required this.caTotal});
  final BeneficeProduit produit;
  final int rang;
  final int caTotal;

  Color get _couleurBenefice =>
      produit.benefice > 0 ? Neon.emeraude : produit.benefice < 0 ? Neon.crimson : Neon.gris;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final partCA = caTotal > 0 ? produit.ca / caTotal : 0.0;
    final couleur = _couleurBenefice;
    final top3 = rang <= 3;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            SizedBox(
              width: 28,
              child: Text(
                '#$rang',
                style: TextStyle(
                  color: top3 ? Neon.ambre : Neon.gris,
                  fontWeight: top3 ? FontWeight.w800 : FontWeight.normal,
                  fontSize: 12,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(produit.produit,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  Text(
                    '${produit.categorie}  ·  ${produit.quantite} vendu${produit.quantite > 1 ? 's' : ''}',
                    style: const TextStyle(color: Neon.gris, fontSize: 11),
                  ),
                ],
              ),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(
                Fcfa.formater(produit.benefice),
                style: TextStyle(
                    color: couleur,
                    fontWeight: FontWeight.w700,
                    fontSize: 13),
              ),
              Text(
                'marge ${produit.margePct} %',
                style: TextStyle(color: couleur.withValues(alpha: 0.70), fontSize: 11),
              ),
            ]),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            const SizedBox(width: 28),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: partCA.clamp(0, 1),
                  minHeight: 4,
                  backgroundColor: Neon.bordure,
                  valueColor: AlwaysStoppedAnimation(couleur.withValues(alpha: 0.6)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              Fcfa.formater(produit.ca),
              style: const TextStyle(color: Neon.gris, fontSize: 11),
            ),
          ]),
          if (produit.prixAchatUnitaire > 0) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 28),
              child: Text(
                'Achat ${Fcfa.formater(produit.prixAchatUnitaire)}'
                '  →  Vente ${Fcfa.formater(produit.prixVenteUnitaire)} / unité',
                style: const TextStyle(color: Neon.gris, fontSize: 11),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Liste par catégorie — CA vs Achats liés vs Bénéfice
// ---------------------------------------------------------------------------

class _ListeCategories extends StatelessWidget {
  const _ListeCategories({required this.categories, required this.caTotal});
  final List<BeneficeCategorie> categories;
  final int caTotal;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) {
      return const Center(child: Text('Aucune vente sur cette période.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: categories.length,
      itemBuilder: (ctx, i) => _CarteCategorie(
        cat: categories[i],
        caTotal: caTotal,
        rang: i + 1,
      ),
    );
  }
}

class _CarteCategorie extends StatelessWidget {
  const _CarteCategorie(
      {required this.cat, required this.caTotal, required this.rang});
  final BeneficeCategorie cat;
  final int caTotal;
  final int rang;

  Color get _couleur =>
      cat.benefice > 0 ? Neon.emeraude : cat.benefice < 0 ? Neon.crimson : Neon.gris;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final partCA = caTotal > 0 ? cat.ca / caTotal : 0.0;
    final couleur = _couleur;
    final marge = cat.ca > 0 ? (cat.benefice / cat.ca * 100).round() : 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Neon.carte,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Neon.bordure),
      ),
      child: Column(
        children: [
          // ── En-tête catégorie ─────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    cat.categorie,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '${cat.nbProduits} produit${cat.nbProduits > 1 ? 's' : ''}'
                    '  ·  ${cat.quantite} vendu${cat.quantite > 1 ? 's' : ''}',
                    style: const TextStyle(color: Neon.gris, fontSize: 11),
                  ),
                ]),
              ),
              // Bénéfice net + marge
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(
                  Fcfa.formater(cat.benefice),
                  style: TextStyle(
                      color: couleur, fontWeight: FontWeight.w800, fontSize: 15),
                ),
                Text(
                  'marge $marge %',
                  style: TextStyle(color: couleur.withValues(alpha: 0.75), fontSize: 11),
                ),
              ]),
            ]),
          ),

          // ── Barre CA vs Coût ──────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Barre double : coût en dessous (ambre), CA au-dessus (cyan)
                Stack(
                  children: [
                    // Fond = part du CA global
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: partCA.clamp(0, 1),
                        minHeight: 8,
                        backgroundColor: Neon.bordure,
                        valueColor: const AlwaysStoppedAnimation(Neon.cyan),
                      ),
                    ),
                    // Superposition = part du coût sur le CA
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: cat.ca > 0
                            ? (cat.cout / cat.ca * partCA).clamp(0, 1)
                            : 0,
                        minHeight: 8,
                        backgroundColor: Colors.transparent,
                        valueColor: AlwaysStoppedAnimation(
                            Neon.ambre.withValues(alpha: 0.75)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Row(children: [
                  _Legende(color: Neon.cyan, label: 'CA'),
                  SizedBox(width: 12),
                  _Legende(color: Neon.ambre, label: 'Achats liés'),
                ]),
              ],
            ),
          ),

          // ── Ligne de données CA / Achats liés / Part CA ───────────────
          Container(
            decoration: const BoxDecoration(
              color: Neon.carteHaute,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(14)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _PillInfo(
                  label: 'CA',
                  valeur: Fcfa.formater(cat.ca),
                  couleur: Neon.cyan,
                ),
                const _DividerV(),
                _PillInfo(
                  label: 'Achats liés',
                  valeur: Fcfa.formater(cat.cout),
                  couleur: Neon.ambre,
                ),
                const _DividerV(),
                _PillInfo(
                  label: 'Part du CA',
                  valeur: '${(partCA * 100).round()} %',
                  couleur: Neon.gris,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Legende extends StatelessWidget {
  const _Legende({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
          width: 8, height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: Neon.gris, fontSize: 10)),
      ]);
}

class _DividerV extends StatelessWidget {
  const _DividerV();
  @override
  Widget build(BuildContext context) => Container(
        width: 1, height: 28,
        color: Neon.bordure,
      );
}

class _PillInfo extends StatelessWidget {
  const _PillInfo({required this.label, required this.valeur, required this.couleur});
  final String label;
  final String valeur;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(valeur,
              style: TextStyle(
                  color: couleur, fontWeight: FontWeight.w600, fontSize: 12)),
          Text(label, style: const TextStyle(color: Neon.gris, fontSize: 10)),
        ],
      );
}

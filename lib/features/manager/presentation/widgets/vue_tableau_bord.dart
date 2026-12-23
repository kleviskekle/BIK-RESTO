import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../equipe/presentation/barre_objectif.dart';
import '../../../equipe/presentation/challenge_equipe.dart';
import '../../../equipe/presentation/gamification_providers.dart';
import '../../../mise_en_place/presentation/suivi_mise_en_place.dart';
import '../../../stock_cuisine/presentation/vue_stock_cuisine.dart';
import '../../domain/entities/manager_entities.dart';
import '../controllers/manager_providers.dart';
import '../controllers/ventes_semaine_providers.dart';
import 'bilan_brochettes.dart';
import 'carte_encaissements_serveuses.dart';
import 'carte_reactivite.dart';
import 'graphique_semaine.dart';

/// Colonnes de la grille KPI : 2 sur téléphone, 4 sur tablette / ordinateur.
@visibleForTesting
int colonnesKpi(double largeur) => largeur >= 840 ? 4 : 2;

/// Tableau de bord du jour (« Dark Cyber ») : carte héro « Encaissé
/// aujourd'hui » en pleine largeur, grille d'indicateurs, jauges néon.
class VueTableauBord extends ConsumerWidget {
  const VueTableauBord({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tableau = ref.watch(tableauBordProvider);

    return RefreshIndicator(
      color: Neon.cyan,
      onRefresh: () {
        ref.invalidate(bilanBrochettesProvider);
        ref.invalidate(progressionObjectifsProvider);
        ref.invalidate(ventesSemaineProvider);
        return ref.refresh(tableauBordProvider.future);
      },
      child: tableau.when(
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [
          Padding(padding: const EdgeInsets.all(32), child: Text('$e', textAlign: TextAlign.center)),
        ]),
        data: (t) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            BarreObjectif(marge: 0, onModifier: () => ouvrirParametresJeu(context)),
            const SizedBox(height: 8),
            _GrilleKpi(t),
            const SizedBox(height: 12),
            const _CarteSolde(),
            const SizedBox(height: 12),
            CarteStockCuisine(onOuvrir: () => context.go('${Routes.manager}?section=stocks')),
            CarteMiseEnPlace(onOuvrir: () => context.go('${Routes.manager}?section=mise-en-place')),
            const SizedBox(height: 16),
            LayoutBuilder(builder: (context, c) {
              final blocs = [
                _BlocJauges(titre: 'Encaissé par activité', lignes: t.parActivite),
                _BlocJauges(titre: 'Par mode de paiement', lignes: t.parMode),
                _BlocJauges(titre: 'Par serveuse', lignes: t.parServeuse),
              ];
              if (c.maxWidth < 900) {
                return Column(
                  children: [
                    for (final b in blocs) Padding(padding: const EdgeInsets.only(bottom: 12), child: b),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < blocs.length; i++)
                    Expanded(
                      child: Padding(padding: EdgeInsets.only(right: i < blocs.length - 1 ? 12 : 0), child: blocs[i]),
                    ),
                ],
              );
            }),
            const SizedBox(height: 12),
            const CarteEncaissementsServeuses(),
            const SizedBox(height: 12),
            const CarteReactivite(),
            const SizedBox(height: 12),
            const BilanBrochettes(),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Grille KPI
// ---------------------------------------------------------------------------

class _GrilleKpi extends StatelessWidget {
  const _GrilleKpi(this.t);

  final TableauBord t;

  @override
  Widget build(BuildContext context) {
    const ecart = 12.0;
    return LayoutBuilder(builder: (context, c) {
      final colonnes = colonnesKpi(c.maxWidth);
      final largeur = (c.maxWidth - ecart * (colonnes - 1)) / colonnes;
      final cartes = [
        _Kpi(
          titre: 'Ticket moyen',
          valeur: Fcfa.formater(t.ticketMoyen),
          detail: 'sur les commandes encaissées',
          accent: Neon.cyan,
        ),
        _Kpi(
          titre: 'Commandes du jour',
          valeur: '${t.nbCommandes}',
          detail: '${t.nbEnCuisine} en cuisine',
          accent: Neon.cyan,
          live: t.nbEnCuisine > 0,
        ),
        _Kpi(
          titre: 'Reste à encaisser',
          valeur: Fcfa.formater(t.montantAEncaisser),
          detail: '${t.nbAEncaisser} commande${t.nbAEncaisser > 1 ? 's' : ''}',
          accent: Neon.ambre,
        ),
        _Kpi(
          titre: 'Annulations',
          valeur: '${t.nbAnnulees}',
          detail: Fcfa.formater(t.montantAnnule),
          accent: Neon.crimson,
        ),
      ];
      return Wrap(
        spacing: ecart,
        runSpacing: ecart,
        children: [
          // Carte héro : pleine largeur (span 2 / span 4)
          SizedBox(width: c.maxWidth, child: CarteEncaisseAujourdhui(t)),
          for (final k in cartes) SizedBox(width: largeur, child: k),
        ],
      );
    });
  }
}

/// Fond « verre dépoli » + bordure fine + micro-lueur de la couleur d'accent.
BoxDecoration _verre(Color accent, {double lueur = 0.10}) => BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color.alphaBlend(accent.withValues(alpha: 0.05), Neon.carte), Neon.carte],
      ),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Neon.bordure),
      boxShadow: [
        BoxShadow(color: accent.withValues(alpha: lueur), blurRadius: 18, spreadRadius: -6),
        const BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4)),
      ],
    );

TextStyle get _styleTitre => TextStyle(fontSize: 11, letterSpacing: 0.5, fontWeight: FontWeight.w500, color: Neon.gris);

/// « Encaissé aujourd'hui » : montant en grand, graphique de la semaine à
/// droite (chiffre d'affaires et commandes de lundi à dimanche), part
/// encaissée / reste.
@visibleForTesting
class CarteEncaisseAujourdhui extends StatelessWidget {
  const CarteEncaisseAujourdhui(this.t, {super.key});

  final TableauBord t;

  @override
  Widget build(BuildContext context) {
    final total = t.caEncaisse + t.montantAEncaisser;
    final part = total == 0 ? 0.0 : t.caEncaisse / total;

    return DecoratedBox(
      decoration: _verre(Neon.emeraude, lueur: 0.18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Encaissé aujourd’hui', style: _styleTitre)),
                _Pastille(
                  texte: '${t.nbEncaissees} commande${t.nbEncaissees > 1 ? 's' : ''}',
                  couleur: Neon.emeraude,
                ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(builder: (context, c) {
              final largeurGraphique = (c.maxWidth * 0.5).clamp(140.0, 260.0);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        Fcfa.formater(t.caEncaisse),
                        style: Neon.chiffres.copyWith(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1,
                          color: Neon.emeraude,
                          shadows: [Shadow(color: Neon.emeraude.withValues(alpha: 0.45), blurRadius: 18)],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(width: largeurGraphique, child: const GraphiqueSemaine()),
                ],
              );
            }),
            if (total > 0) ...[
              const SizedBox(height: 14),
              // Répartition encaissé / reste à encaisser
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 6,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: (part * 1000).round(),
                        child: const ColoredBox(color: Neon.emeraude),
                      ),
                      if (part < 1) const SizedBox(width: 2),
                      Expanded(
                        flex: ((1 - part) * 1000).round(),
                        child: const ColoredBox(color: Neon.ambre),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  _Legende(couleur: Neon.emeraude, texte: 'Encaissé ${(part * 100).round()} %'),
                  _Legende(couleur: Neon.ambre, texte: 'À encaisser ${Fcfa.formater(t.montantAEncaisser)}'),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.titre,
    required this.valeur,
    required this.detail,
    required this.accent,
    this.live = false,
  });

  final String titre;
  final String valeur;
  final String detail;
  final Color accent;

  /// Voyant lumineux pulsant (activité en cours).
  final bool live;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: _verre(accent),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Repère de couleur (l'identité ne repose pas que sur la couleur : le titre la porte aussi)
                DecoratedBox(
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2)),
                  child: const SizedBox(width: 3, height: 12),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(titre, maxLines: 1, overflow: TextOverflow.ellipsis, style: _styleTitre),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                valeur,
                style: Neon.chiffres.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: Neon.texte,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                if (live) ...[
                  _VoyantPulsant(couleur: accent),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: Neon.gris),
                  ),
                ),
                if (live) ...[
                  const SizedBox(width: 6),
                  Text('Live',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: accent, letterSpacing: 0.5)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Point lumineux qui « respire ». Immobile si l'appareil demande de réduire
/// les animations (accessibilité).
class _VoyantPulsant extends StatefulWidget {
  const _VoyantPulsant({required this.couleur});

  final Color couleur;

  @override
  State<_VoyantPulsant> createState() => _VoyantPulsantState();
}

class _VoyantPulsantState extends State<_VoyantPulsant> with SingleTickerProviderStateMixin {
  late final AnimationController _anim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _anim.stop();
      _anim.value = 0.5;
    } else if (!_anim.isAnimating) {
      _anim.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Activité en cours',
      child: AnimatedBuilder(
        animation: _anim,
        builder: (_, __) {
          final v = Curves.easeInOut.transform(_anim.value);
          return Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: widget.couleur,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: widget.couleur.withValues(alpha: 0.25 + 0.5 * v),
                  blurRadius: 4 + 8 * v,
                  spreadRadius: 1 + 2 * v,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Pastille extends StatelessWidget {
  const _Pastille({required this.texte, required this.couleur});

  final String texte;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: couleur.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(texte, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Neon.texte)),
      ),
    );
  }
}

class _Legende extends StatelessWidget {
  const _Legende({required this.couleur, required this.texte});

  final Color couleur;
  final String texte;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: couleur, shape: BoxShape.circle),
          child: const SizedBox.square(dimension: 8),
        ),
        const SizedBox(width: 6),
        Text(texte, style: Neon.chiffres.copyWith(fontSize: 12, color: Neon.gris)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Jauges néon (une seule teinte : ce sont des montants encaissés)
// ---------------------------------------------------------------------------

class _BlocJauges extends StatelessWidget {
  const _BlocJauges({required this.titre, required this.lignes});

  final String titre;
  final List<Ventilation> lignes;

  @override
  Widget build(BuildContext context) {
    final total = lignes.fold<int>(0, (s, l) => s + l.montant);
    final max = lignes.fold<int>(0, (m, l) => l.montant > m ? l.montant : m);

    return DecoratedBox(
      decoration: _verre(Neon.emeraude, lueur: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titre, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Neon.texte)),
            const SizedBox(height: 14),
            if (lignes.isEmpty || max == 0)
              Text('Aucune vente encaissée aujourd’hui.', style: TextStyle(color: Neon.gris))
            else
              for (final l in lignes) _Jauge(ligne: l, total: total, max: max),
          ],
        ),
      ),
    );
  }
}

class _Jauge extends StatelessWidget {
  const _Jauge({required this.ligne, required this.total, required this.max});

  final Ventilation ligne;
  final int total;
  final int max;

  @override
  Widget build(BuildContext context) {
    final l = ligne;
    final pourcent = total == 0 ? 0 : (100 * l.montant / total).round();
    return Tooltip(
      message: '${l.libelle} : ${Fcfa.formater(l.montant)} ($pourcent %)'
          '${l.nombre == null ? '' : ' · ${l.nombre} commande${l.nombre! > 1 ? 's' : ''}'}',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.libelle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: Neon.texte),
                  ),
                ),
                Text('$pourcent %', style: Neon.chiffres.copyWith(fontSize: 12, color: Neon.gris)),
                const SizedBox(width: 10),
                Text(
                  Fcfa.formater(l.montant),
                  style: Neon.chiffres.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: Neon.texte),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Piste discrète + barre à dégradé émeraude, extrémité arrondie, légère lueur
            LayoutBuilder(
              builder: (context, c) {
                final largeur = l.montant == 0 ? 0.0 : (c.maxWidth * l.montant / max).clamp(4.0, c.maxWidth);
                return Stack(
                  children: [
                    Container(
                      height: 6,
                      decoration: BoxDecoration(color: Neon.bordure, borderRadius: BorderRadius.circular(4)),
                    ),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: largeur),
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.easeOutCubic,
                      builder: (_, w, __) => Container(
                        height: 6,
                        width: w,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          gradient: const LinearGradient(colors: [Color(0xFF047857), Neon.emeraude]),
                          boxShadow: [BoxShadow(color: Neon.emeraude.withValues(alpha: 0.35), blurRadius: 8)],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Carte Solde net (CA - Achats)
// ---------------------------------------------------------------------------

class _CarteSolde extends ConsumerWidget {
  const _CarteSolde();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(totauxFinanciersProvider).when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (t) {
        final accentMois = t.soldeMois >= 0 ? Neon.emeraude : Neon.crimson;
        return DecoratedBox(
          decoration: _verre(accentMois, lueur: 0.08),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.balance_outlined, size: 14, color: accentMois),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'SOLDE NET  (CA - ACHATS)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w700,
                        color: accentMois,
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                _LigneSolde(label: "Aujourd'hui", solde: t.soldeJour),
                _LigneSolde(label: 'Ce mois', solde: t.soldeMois),
                _LigneSolde(label: "Cette année", solde: t.soldeAnnee),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _LigneSolde extends StatelessWidget {
  const _LigneSolde({required this.label, required this.solde});
  final String label;
  final int solde;

  @override
  Widget build(BuildContext context) {
    final couleur =
        solde > 0 ? Neon.emeraude : solde < 0 ? Neon.crimson : Neon.gris;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(children: [
        Expanded(
          child: Text(label, style: TextStyle(fontSize: 12, color: Neon.gris)),
        ),
        Text(
          solde < 0 ? '-${Fcfa.formater(-solde)}' : Fcfa.formater(solde),
          style: Neon.chiffres.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: couleur,
          ),
        ),
      ]),
    );
  }
}

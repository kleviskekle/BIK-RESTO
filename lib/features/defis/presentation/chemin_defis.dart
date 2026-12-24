import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/defi.dart';
import 'annonces_defis.dart';
import 'defis_providers.dart';

// ═════════════════════════════════════════════════════════════════════════════
// Chemin des défis (serveuse) : boutons ronds en relief reliés en chemin,
// fait / en cours / à venir, et un coffre au bout.
// ═════════════════════════════════════════════════════════════════════════════

/// Palette des défis, reprise de Resto Manager : vert émeraude de
/// « Encaissé » pour ce qui est gagné, orange de l'écran serveuse pour le défi
/// en cours, or pour les montants à gagner (ressort sur fond sombre comme
/// sur fond clair, à la place de l'ancien violet peu lisible en sombre).
abstract final class CouleursDefis {
  static const reussi = Color(0xFF10B981);
  static const reussiFonce = Color(0xFF059669);
  static const enCours = Color(0xFFF97316);
  static const enCoursFonce = Color(0xFFEA580C);
  static const gain = Color(0xFF7C3AED);
  static const gainTexte = Color(0xFF6D28D9);
  static const gainFond = Color(0xFFF5F3FF);
  static const or = Color(0xFFF59E0B);

  /// Or vif des montants sur fond sombre (contraste ≈ 11:1 sur #1C1B1A).
  static const prixSombre = Color(0xFFFFC233);

  /// Ambre foncé des montants sur fond clair (contraste ≈ 5:1 sur blanc).
  static const prixClair = Color(0xFFB45309);

  /// Pastille or des paliers (trophée, pièce) et son icône foncée.
  static const pastillePrix = Color(0xFFFFB300);
  static const iconePrix = Color(0xFF3B2300);

  /// Couleur des montants (« 700 F à gagner », « +700 F ») selon le thème.
  static Color prix(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? prixSombre : prixClair;
}

/// Montant d'un texte : « 700 F », « +1 500 F » (espaces insécables de
/// [montantCourt]).
final _motifMontant = RegExp(r'\+?\d+(?:\u00A0\d{3})*\u00A0F(?![A-Za-z])');

/// Texte dont les montants sont mis en or gras, pour qu'ils attirent l'œil.
class TexteAvecPrix extends StatelessWidget {
  const TexteAvecPrix(this.texte, {super.key, this.style, this.maxLines, this.overflow, this.textAlign});

  final String texte;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final stylePrix = TextStyle(color: CouleursDefis.prix(context), fontWeight: FontWeight.w900);
    final morceaux = <InlineSpan>[];
    var debut = 0;
    for (final m in _motifMontant.allMatches(texte)) {
      if (m.start > debut) morceaux.add(TextSpan(text: texte.substring(debut, m.start)));
      morceaux.add(TextSpan(text: m.group(0), style: stylePrix));
      debut = m.end;
    }
    if (debut < texte.length) morceaux.add(TextSpan(text: texte.substring(debut)));
    return Text.rich(TextSpan(children: morceaux),
        style: style, maxLines: maxLines, overflow: overflow, textAlign: textAlign);
  }
}

/// Couleurs d'un bouton du chemin : face et relief (dessous plus foncé).
class CouleursNoeud {
  const CouleursNoeud(this.face, this.relief, this.icone);
  final Color face;
  final Color relief;
  final Color icone;

  static const vert = CouleursNoeud(CouleursDefis.reussi, CouleursDefis.reussiFonce, Colors.white);
  static const or = CouleursNoeud(CouleursDefis.enCours, CouleursDefis.enCoursFonce, Colors.white);

  static CouleursNoeud gris(Brightness b) => b == Brightness.dark
      ? const CouleursNoeud(Color(0xFF37464F), Color(0xFF263238), Color(0xFF6B7C85))
      : const CouleursNoeud(Color(0xFFE5E5E5), Color(0xFFC4C4C4), Color(0xFFAFAFAF));

  static CouleursNoeud pour(EtatDefi e, Brightness b) => switch (e) {
        EtatDefi.reussi => vert,
        EtatDefi.enCours => or,
        _ => gris(b),
      };
}

IconData _icone(EtatDefi e) => switch (e) {
      EtatDefi.reussi => Icons.star_rounded,
      EtatDefi.enCours => Icons.local_fire_department_rounded,
      EtatDefi.aVenir => Icons.schedule_rounded,
      EtatDefi.pris => Icons.emoji_events_rounded,
      EtatDefi.manque => Icons.close_rounded,
      EtatDefi.arrete => Icons.block_rounded,
    };

/// Bouton rond en relief. En cours : anneau d'avancement et pulsation.
class NoeudDefi extends StatelessWidget {
  const NoeudDefi({super.key, required this.defi, required this.etat, this.taille = 64, this.onTap});

  final Defi defi;
  final EtatDefi etat;
  final double taille;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = CouleursNoeud.pour(etat, Theme.of(context).brightness);
    final relief = taille * 0.09;
    final bouton = SizedBox(
      width: taille,
      height: taille + relief,
      child: Stack(
        children: [
          Positioned(
            top: relief,
            child: Container(
              width: taille,
              height: taille,
              decoration: BoxDecoration(color: c.relief, shape: BoxShape.circle),
            ),
          ),
          Container(
            width: taille,
            height: taille,
            decoration: BoxDecoration(
              color: c.face,
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: const Alignment(-0.35, -0.45),
                radius: 0.9,
                colors: [Color.lerp(c.face, Colors.white, 0.18)!, c.face],
              ),
            ),
            child: Icon(_icone(etat), color: c.icone, size: taille * 0.5),
          ),
        ],
      ),
    );

    Widget contenu = bouton;
    if (etat == EtatDefi.enCours) {
      final anneau = taille + taille * 0.32;
      contenu = SizedBox(
        width: anneau,
        height: anneau + relief,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            SizedBox(
              width: anneau,
              height: anneau,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: defi.progression),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => CircularProgressIndicator(
                  value: v,
                  strokeWidth: taille * 0.09,
                  strokeCap: StrokeCap.round,
                  color: CouleursDefis.reussi,
                  backgroundColor: CouleursNoeud.gris(Theme.of(context).brightness).face,
                ),
              ),
            ),
            Positioned(top: (anneau - taille) / 2, child: _Pulsation(child: bouton)),
          ],
        ),
      );
    }

    return Semantics(
      button: onTap != null,
      label: '${defi.nomProduits}, ${defi.vendus} sur ${defi.quantite}',
      child: GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: contenu,
      ),
    );
  }
}

class _Pulsation extends StatefulWidget {
  const _Pulsation({required this.child});
  final Widget child;

  @override
  State<_Pulsation> createState() => _PulsationState();
}

class _PulsationState extends State<_Pulsation> with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
        scale: Tween(begin: 0.94, end: 1.04).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut)),
        child: widget.child,
      );
}

/// Coffre du bout du chemin : ouvert et doré quand tout est gagné.
class CoffreDefis extends StatelessWidget {
  const CoffreDefis({super.key, required this.ouvert, this.taille = 56});

  final bool ouvert;
  final double taille;

  @override
  Widget build(BuildContext context) {
    final gris = CouleursNoeud.gris(Theme.of(context).brightness);
    final corps = ouvert ? const Color(0xFFB7791F) : gris.relief;
    final bande = ouvert ? CouleursDefis.or : gris.face;
    final w = taille;
    final h = taille * 0.82;
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          if (ouvert)
            Positioned(
              bottom: h * 0.5,
              child: Icon(Icons.auto_awesome, color: const Color(0xFFFFD54F), size: w * 0.55),
            ),
          // Corps
          Container(
            width: w,
            height: h * 0.58,
            decoration: BoxDecoration(color: corps, borderRadius: BorderRadius.circular(w * 0.1)),
          ),
          // Couvercle (penché quand ouvert)
          Positioned(
            bottom: h * 0.52,
            child: Transform.rotate(
              angle: ouvert ? -0.35 : 0,
              alignment: Alignment.bottomLeft,
              child: Container(
                width: w,
                height: h * 0.36,
                decoration: BoxDecoration(
                  color: Color.lerp(corps, Colors.black, 0.08),
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(w * 0.22), bottom: Radius.circular(w * 0.05)),
                ),
              ),
            ),
          ),
          // Bandes et serrure
          Positioned(left: w * 0.16, bottom: 0, child: Container(width: w * 0.12, height: h * 0.9, color: bande)),
          Positioned(right: w * 0.16, bottom: 0, child: Container(width: w * 0.12, height: h * 0.9, color: bande)),
          Positioned(
            bottom: h * 0.34,
            child: Container(
              width: w * 0.24,
              height: w * 0.24,
              decoration:
                  BoxDecoration(color: bande, shape: BoxShape.circle, border: Border.all(color: corps, width: 2)),
            ),
          ),
        ],
      ),
    );
  }
}

String _compteARebours(Duration d) {
  if (d.isNegative) return 'terminé';
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h > 0) return '${h}h${m.toString().padLeft(2, '0')}';
  if (d.inMinutes > 0) return '$m min';
  return 'moins d\'1 min';
}

String phraseEtat(Defi d, EtatDefi e, DateTime maintenant) => switch (e) {
      EtatDefi.reussi => 'Gagné : ${montantCourt(d.bonusGagneCfa)} ajoutés à votre pourboire',
      EtatDefi.enCours => d.prochainPalier == null
          ? 'Objectif gagné par ${d.gagnante} · reste ${_compteARebours(d.fin.difference(maintenant))}'
          : '${phraseRestant(d)} · reste ${_compteARebours(d.fin.difference(maintenant))}',
      EtatDefi.aVenir => 'Commence à ${heure(d.debut)} · ${montantCourt(d.bonusTotalCfa)} à gagner',
      EtatDefi.pris => 'Gagné par ${d.gagnante}',
      EtatDefi.manque => 'Terminé à ${heure(d.fin)} · ${d.vendus}/${d.quantite}',
      EtatDefi.arrete => 'Arrêté par le gérant',
    };

// ─────────────────────────────────────────────────────────────────────────────
// Barre d'avancement avec paliers
// ─────────────────────────────────────────────────────────────────────────────

/// Barre verte avec un repère par palier (pièce dorée, cochée une fois gagnée).
class BarrePaliers extends StatelessWidget {
  const BarrePaliers({super.key, required this.defi, this.hauteur = 10, this.montants = true});

  final Defi defi;
  final double hauteur;

  /// Affiche le gain sous chaque repère.
  final bool montants;

  @override
  Widget build(BuildContext context) {
    final gris = CouleursNoeud.gris(Theme.of(context).brightness).face;
    final paliers = defi.tousPaliers;
    final pastille = hauteur + 10;
    return LayoutBuilder(builder: (context, c) {
      final largeur = c.maxWidth;
      double x(int seuil) => (largeur * seuil / defi.quantite).clamp(pastille / 2, largeur - pastille / 2);
      return SizedBox(
        height: pastille + (montants ? 16 : 0),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: (pastille - hauteur) / 2,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(hauteur),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: defi.progression),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => LinearProgressIndicator(
                    value: v,
                    minHeight: hauteur,
                    color: CouleursDefis.reussi,
                    backgroundColor: gris,
                  ),
                ),
              ),
            ),
            for (final p in paliers) ...[
              Positioned(
                left: x(p.seuil) - pastille / 2,
                top: 0,
                child: Container(
                  width: pastille,
                  height: pastille,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.gagne ? CouleursDefis.reussi : CouleursDefis.pastillePrix,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Icon(
                    p.gagne ? Icons.check_rounded : (p.final_ ? Icons.emoji_events_rounded : Icons.paid_rounded),
                    size: pastille * 0.6,
                    color: p.gagne ? Colors.white : CouleursDefis.iconePrix,
                  ),
                ),
              ),
              if (montants)
                Positioned(
                  left: (x(p.seuil) - 32).clamp(0.0, largeur - 64),
                  width: 64,
                  top: pastille + 1,
                  child: Text(
                    '${p.seuil} · ${montantCourt(p.bonusCfa)}',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.visible,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: p.gagne ? CouleursDefis.reussiFonce : CouleursDefis.prix(context),
                    ),
                  ),
                ),
            ],
          ],
        ),
      );
    });
  }
}

String _rang(int r) => r == 1 ? '1re' : '${r}e';

/// « Course : tu es 2e · Catherine mène avec 7 ».
String? phraseCourse(Defi d) {
  final rang = d.monRang;
  if (rang == null) return null;
  final tete = d.classement.first;
  if (rang == 1) {
    final second = d.classement[1];
    return tete.vendus == second.vendus
        ? 'Course : égalité avec ${second.nom} (${tete.vendus})'
        : 'Course : vous menez, ${second.nom} suit avec ${second.vendus}';
  }
  return 'Course : vous êtes ${_rang(rang)} · ${tete.nom} mène avec ${tete.vendus}';
}

// ─────────────────────────────────────────────────────────────────────────────
// Bandeau compact sur les écrans de la serveuse
// ─────────────────────────────────────────────────────────────────────────────

/// Mini chemin du jour + rappel du défi en cours. Rien si aucun défi.
/// [onAjouter] : ajoute un produit du défi à la commande (bouton de la page).
class BandeauDefis extends ConsumerWidget {
  const BandeauDefis({super.key, this.onAjouter});

  final void Function(String produitId)? onAjouter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defis = ref.watch(mesDefisProvider).valueOrNull;
    if (defis == null || !defis.eligible || defis.chemin.isEmpty) return const SizedBox.shrink();
    final maintenant = ref.watch(maintenantDefisProvider);
    final chemin = defis.chemin;
    final enAvant = defis.enAvant(maintenant);
    final tousGagnes = chemin.every((d) => d.gagne);
    final couleurs = Theme.of(context).colorScheme;
    final etatAvant = enAvant?.etat(maintenant);
    final course = enAvant != null && etatAvant == EtatDefi.enCours ? phraseCourse(enAvant) : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Material(
        color: couleurs.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: etatAvant == EtatDefi.enCours ? CouleursDefis.enCours : couleurs.outlineVariant,
            width: etatAvant == EtatDefi.enCours ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => ouvrirCheminDefis(context, onAjouter: onAjouter),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (var i = 0; i < chemin.length; i++) ...[
                              if (i > 0) _Trait(fait: chemin[i - 1].gagne),
                              NoeudDefi(
                                defi: chemin[i],
                                etat: chemin[i].etat(maintenant),
                                taille: chemin[i].id == enAvant?.id ? 30 : 24,
                              ),
                            ],
                            _Trait(fait: tousGagnes),
                            CoffreDefis(ouvert: tousGagnes, taille: 26),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('Bonus défis', style: TextStyle(fontSize: 11, color: couleurs.onSurfaceVariant)),
                        Text(
                          montantCourt(defis.bonusJourCfa),
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w900, color: CouleursDefis.prix(context)),
                        ),
                      ],
                    ),
                    Icon(Icons.chevron_right, color: couleurs.onSurfaceVariant),
                  ],
                ),
                if (enAvant != null) ...[
                  const SizedBox(height: 6),
                  TexteAvecPrix(
                    phraseEtat(enAvant, etatAvant!, maintenant),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: couleurs.onSurface),
                  ),
                  if (etatAvant == EtatDefi.enCours) ...[
                    const SizedBox(height: 4),
                    BarrePaliers(defi: enAvant, hauteur: 8, montants: false),
                  ],
                  if (course != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(course,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: couleurs.onSurfaceVariant)),
                    ),
                ] else if (tousGagnes)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Tous les défis du jour sont gagnés. Bravo !',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: couleurs.onSurface)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Trait extends StatelessWidget {
  const _Trait({required this.fait});
  final bool fait;

  @override
  Widget build(BuildContext context) => Container(
        width: 14,
        height: 4,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: fait ? CouleursDefis.reussi : CouleursNoeud.gris(Theme.of(context).brightness).face,
          borderRadius: BorderRadius.circular(2),
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Page plein écran : défi du moment, course, puis le chemin
// ─────────────────────────────────────────────────────────────────────────────

Future<void> ouvrirCheminDefis(BuildContext context, {void Function(String produitId)? onAjouter}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PageCheminDefis(onAjouter: onAjouter), fullscreenDialog: true),
    );

class PageCheminDefis extends ConsumerWidget {
  const PageCheminDefis({super.key, this.onAjouter});

  /// Ajoute un produit à la commande en cours ; la page se ferme ensuite.
  final void Function(String produitId)? onAjouter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defis = ref.watch(mesDefisProvider).valueOrNull ?? MesDefis.vide;
    final maintenant = ref.watch(maintenantDefisProvider);
    final chemin = defis.chemin;
    final enAvant = defis.enAvant(maintenant);
    final tousGagnes = chemin.isNotEmpty && chemin.every((d) => d.gagne);
    final couleurs = Theme.of(context).colorScheme;
    const amplitude = 52.0;

    return Scaffold(
      appBar: AppBar(title: const Text('Mes défis du jour')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(mesDefisProvider.notifier).rafraichir(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (enAvant != null)
              CarteDefiDuMoment(
                defi: enAvant,
                maintenant: maintenant,
                onAjouter: onAjouter == null
                    ? null
                    : (id) {
                        Navigator.of(context).pop();
                        onAjouter!(id);
                      },
              )
            else
              _EnTete(defis: defis, maintenant: maintenant),
            const SizedBox(height: 20),
            if (chemin.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Pas de défi pour le moment. Votre gérant peut en lancer à tout moment : ils apparaîtront ici.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: couleurs.onSurfaceVariant),
                ),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: Text('Le chemin du jour',
                        style: TextStyle(fontWeight: FontWeight.w800, color: couleurs.onSurface, fontSize: 16)),
                  ),
                  Text('Gagné : ${montantCourt(defis.bonusJourCfa)}',
                      style: TextStyle(fontWeight: FontWeight.w900, color: CouleursDefis.prix(context))),
                ],
              ),
              const SizedBox(height: 12),
            ],
            for (var i = 0; i < chemin.length; i++)
              _EtapeChemin(
                defi: chemin[i],
                etat: chemin[i].etat(maintenant),
                decalage: math.sin(i * 0.95) * amplitude,
                maintenant: maintenant,
                onAjouter: onAjouter == null
                    ? null
                    : (id) {
                        Navigator.of(context).pop();
                        onAjouter!(id);
                      },
              ),
            if (chemin.isNotEmpty)
              Transform.translate(
                offset: Offset(math.sin(chemin.length * 0.95) * amplitude, 0),
                child: Column(
                  children: [
                    CoffreDefis(ouvert: tousGagnes, taille: 56),
                    const SizedBox(height: 6),
                    Text(
                      tousGagnes ? 'Coffre ouvert : ${montantCourt(defis.bonusJourCfa)} gagnés !' : 'Coffre du jour',
                      style: TextStyle(fontWeight: FontWeight.w700, color: couleurs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Grande carte du défi en cours (ou du prochain) : avancement avec paliers,
/// temps qui reste, boutons d'ajout rapide et course entre serveuses.
class CarteDefiDuMoment extends StatelessWidget {
  const CarteDefiDuMoment({super.key, required this.defi, required this.maintenant, this.onAjouter});

  final Defi defi;
  final DateTime maintenant;
  final void Function(String produitId)? onAjouter;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final etat = defi.etat(maintenant);
    final enCours = etat == EtatDefi.enCours;
    final reste = enCours ? defi.fin.difference(maintenant) : defi.debut.difference(maintenant);
    final prochain = defi.prochainPalier;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => afficherDetailDefi(context, defi, maintenant, onAjouter: onAjouter),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: couleurs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: enCours ? CouleursDefis.enCours : couleurs.outlineVariant, width: 2),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 4))
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  flex: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: enCours ? CouleursDefis.enCours : couleurs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      enCours ? 'DÉFI DU MOMENT' : 'PROCHAIN DÉFI',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: enCours ? Colors.white : couleurs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Icon(Icons.timer_outlined, size: 18, color: couleurs.onSurfaceVariant),
                const SizedBox(width: 4),
                Flexible(
                  flex: 4,
                  child: Text(
                    enCours ? 'reste ${_compteARebours(reste)}' : 'dans ${_compteARebours(reste)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, color: couleurs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${defi.vendus.clamp(0, defi.quantite)}',
                    style: const TextStyle(
                        fontSize: 40, height: 1, fontWeight: FontWeight.w900, color: CouleursDefis.reussiFonce)),
                Text(' / ${defi.quantite}',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: couleurs.onSurfaceVariant)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(defi.nomProduits,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: couleurs.onSurface)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            BarrePaliers(defi: defi, hauteur: 12),
            const SizedBox(height: 6),
            TexteAvecPrix(
              !enCours
                  ? 'De ${heure(defi.debut)} à ${heure(defi.fin)} · ${montantCourt(defi.bonusTotalCfa)} à gagner'
                  : prochain == null
                      ? (defi.gagne ? 'Objectif atteint, bravo !' : 'Objectif gagné par ${defi.gagnante}')
                      : defi.restantProchain == 1
                          ? 'Plus qu\'une vente pour ${montantCourt(prochain.bonusCfa)} !'
                          : 'Plus que ${defi.restantProchain} pour ${montantCourt(prochain.bonusCfa)}',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: couleurs.onSurface),
            ),
            if (defi.mode == ModeDefi.premiere)
              TexteAvecPrix('La première à ${defi.quantite} gagne ${montantCourt(defi.bonusCfa)}.',
                  style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant)),
            if (enCours && onAjouter != null && prochain != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in defi.produits.take(3))
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: CouleursDefis.enCours,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        onAjouter!(p.id);
                      },
                      icon: const Icon(Icons.add_rounded),
                      label: Text(p.nom, overflow: TextOverflow.ellipsis),
                    ),
                ],
              ),
            ],
            if (defi.classement.length > 1) ...[
              const SizedBox(height: 14),
              Text('La course', style: TextStyle(fontWeight: FontWeight.w800, color: couleurs.onSurface)),
              const SizedBox(height: 6),
              for (var i = 0; i < defi.classement.length && i < 5; i++)
                _LigneCourse(rang: i + 1, ligne: defi.classement[i], quantite: defi.quantite),
            ],
          ],
        ),
      ),
    );
  }
}

class _LigneCourse extends StatelessWidget {
  const _LigneCourse({required this.rang, required this.ligne, required this.quantite});

  final int rang;
  final RangDefi ligne;
  final int quantite;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final medaille = switch (rang) {
      1 => CouleursDefis.or,
      2 => const Color(0xFFB0BEC5),
      3 => const Color(0xFFD7A26C),
      _ => couleurs.surfaceContainerHighest,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          CircleAvatar(
            radius: 11,
            backgroundColor: medaille,
            child:
                Text('$rang', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.black87)),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 86,
            child: Text(
              ligne.moi ? 'Vous' : ligne.nom,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: ligne.moi ? FontWeight.w900 : FontWeight.w600),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: quantite == 0 ? 0 : (ligne.vendus / quantite).clamp(0, 1).toDouble(),
                minHeight: 8,
                color: ligne.moi ? CouleursDefis.reussi : const Color(0xFF94A3B8),
                backgroundColor: couleurs.surfaceContainerHighest,
              ),
            ),
          ),
          SizedBox(
            width: 34,
            child:
                Text('${ligne.vendus}', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

class _EnTete extends StatelessWidget {
  const _EnTete({required this.defis, required this.maintenant});
  final MesDefis defis;
  final DateTime maintenant;

  @override
  Widget build(BuildContext context) {
    final enJeu = defis.bonusEnJeu(maintenant);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: CouleursDefis.enCours,
        borderRadius: BorderRadius.circular(18),
        border: const Border(bottom: BorderSide(color: CouleursDefis.enCoursFonce, width: 5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('BONUS GAGNÉS AUJOURD\'HUI',
                    style: TextStyle(color: Color(0xFFFFEDD5), fontWeight: FontWeight.w800, fontSize: 12)),
                const SizedBox(height: 2),
                Text(montantCourt(defis.bonusJourCfa),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 28)),
                if (enJeu > 0)
                  Text('Encore ${montantCourt(enJeu)} à gagner',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const Icon(Icons.emoji_events_rounded, color: Colors.white, size: 44),
        ],
      ),
    );
  }
}

class _EtapeChemin extends StatelessWidget {
  const _EtapeChemin({
    required this.defi,
    required this.etat,
    required this.decalage,
    required this.maintenant,
    this.onAjouter,
  });

  final Defi defi;
  final EtatDefi etat;
  final double decalage;
  final DateTime maintenant;
  final void Function(String produitId)? onAjouter;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final actif = etat == EtatDefi.enCours;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Transform.translate(
        offset: Offset(decalage, 0),
        child: Column(
          children: [
            NoeudDefi(defi: defi, etat: etat, taille: actif ? 58 : 50, onTap: () => _detail(context)),
            const SizedBox(height: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _detail(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: Column(
                  children: [
                    Text(
                      '${defi.vendus.clamp(0, defi.quantite)}/${defi.quantite} ${defi.nomProduits}',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w800, color: couleurs.onSurface, fontSize: 13),
                    ),
                    Text(
                      etat == EtatDefi.aVenir
                          ? 'À ${heure(defi.debut)} · ${montantCourt(defi.bonusTotalCfa)}'
                          : '${heure(defi.debut)}–${heure(defi.fin)} · ${montantCourt(defi.bonusTotalCfa)}',
                      style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _detail(BuildContext context) => afficherDetailDefi(context, defi, maintenant, onAjouter: onAjouter);
}

class _Ligne extends StatelessWidget {
  const _Ligne(this.icone, this.texte);
  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icone, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(child: Text(texte)),
          ],
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Détails et récompenses d'un défi
// ─────────────────────────────────────────────────────────────────────────────

/// Fiche d'un défi : avancement, récompenses palier par palier, créneau,
/// produits, course et ajout rapide.
Future<void> afficherDetailDefi(
  BuildContext context,
  Defi defi,
  DateTime maintenant, {
  void Function(String produitId)? onAjouter,
}) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (feuille) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (_, defilement) => _FicheDefi(
        defi: defi,
        maintenant: maintenant,
        controleur: defilement,
        onAjouter: onAjouter == null
            ? null
            : (id) {
                Navigator.of(feuille).pop();
                onAjouter(id);
              },
      ),
    ),
  );
}

class _FicheDefi extends StatelessWidget {
  const _FicheDefi({required this.defi, required this.maintenant, required this.controleur, this.onAjouter});

  final Defi defi;
  final DateTime maintenant;
  final ScrollController controleur;
  final void Function(String produitId)? onAjouter;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final etat = defi.etat(maintenant);
    final (libelleEtat, couleurEtat) = switch (etat) {
      EtatDefi.enCours => ('En cours', CouleursDefis.enCours),
      EtatDefi.reussi => ('Gagné', CouleursDefis.reussi),
      EtatDefi.aVenir => ('À venir', couleurs.outline),
      EtatDefi.pris => ('Gagné par ${defi.gagnante}', couleurs.outline),
      EtatDefi.manque => ('Terminé', couleurs.outline),
      EtatDefi.arrete => ('Arrêté', couleurs.outline),
    };
    final paliers = defi.tousPaliers;

    return ListView(
      controller: controleur,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text('${defi.quantite} ${defi.nomProduits}',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: couleurEtat.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: couleurEtat),
              ),
              child: Text(libelleEtat, style: TextStyle(fontWeight: FontWeight.w800, color: couleurEtat)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        TexteAvecPrix(phraseEtat(defi, etat, maintenant),
            style: TextStyle(fontWeight: FontWeight.w600, color: couleurs.onSurfaceVariant)),
        const SizedBox(height: 16),
        BarrePaliers(defi: defi, hauteur: 12),
        const SizedBox(height: 4),
        Text('${defi.vendus} vendus sur ${defi.quantite}', style: TextStyle(color: couleurs.onSurfaceVariant)),
        if (etat == EtatDefi.enCours && onAjouter != null && defi.prochainPalier != null) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in defi.produits.take(4))
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: CouleursDefis.enCours,
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => onAjouter!(p.id),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(p.nom, overflow: TextOverflow.ellipsis),
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(child: Text('Récompenses', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900))),
            Text(
              defi.bonusGagneCfa > 0
                  ? '${montantCourt(defi.bonusGagneCfa)} gagnés sur ${montantCourt(defi.bonusTotalCfa)}'
                  : '${montantCourt(defi.bonusTotalCfa)} à gagner',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: CouleursDefis.prix(context)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final p in paliers) _LigneRecompense(defi: defi, palier: p),
        const SizedBox(height: 6),
        Text('Les gains sont versés dans votre pourboire et payés avec la paie.',
            style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant)),
        const Divider(height: 28),
        _Ligne(Icons.schedule, 'De ${heure(defi.debut)} à ${heure(defi.fin)}${defi.chaqueJour ? ', chaque jour' : ''}'),
        _Ligne(Icons.flag_outlined,
            defi.mode == ModeDefi.premiere ? 'La première à ${defi.quantite} gagne le bonus final' : defi.mode.libelle),
        _Ligne(Icons.restaurant_menu, 'Produits qui comptent : ${defi.produits.map((p) => p.nom).join(', ')}'),
        if (defi.classement.length > 1) ...[
          const SizedBox(height: 18),
          const Text('La course', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          for (var i = 0; i < defi.classement.length; i++)
            _LigneCourse(rang: i + 1, ligne: defi.classement[i], quantite: defi.quantite),
        ],
      ],
    );
  }
}

class _LigneRecompense extends StatelessWidget {
  const _LigneRecompense({required this.defi, required this.palier});

  final Defi defi;
  final PalierDefi palier;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final perdu = palier.final_ && !palier.gagne && defi.gagnante != null;
    final restant = (palier.seuil - defi.vendus).clamp(0, palier.seuil);
    final statut = palier.gagne
        ? 'Gagné'
        : perdu
            ? 'Gagné par ${defi.gagnante}'
            : restant == 1
                ? 'Encore 1 vente'
                : 'Encore $restant ventes';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: palier.gagne ? CouleursDefis.reussi.withValues(alpha: 0.08) : couleurs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palier.gagne ? CouleursDefis.reussi : couleurs.outlineVariant),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: palier.gagne
                ? CouleursDefis.reussi
                : perdu
                    ? couleurs.surfaceContainerHighest
                    : (palier.final_ ? CouleursDefis.enCours : CouleursDefis.pastillePrix),
            child: Icon(
              palier.gagne
                  ? Icons.check_rounded
                  : palier.final_
                      ? Icons.emoji_events_rounded
                      : Icons.paid_rounded,
              color: perdu
                  ? couleurs.outline
                  : (palier.final_ || palier.gagne ? Colors.white : CouleursDefis.iconePrix),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  palier.final_ ? 'Objectif : ${palier.seuil} ventes' : 'Palier : ${palier.seuil} ventes',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(statut,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: palier.gagne ? CouleursDefis.reussiFonce : couleurs.onSurfaceVariant,
                    )),
              ],
            ),
          ),
          Text(
            '+${montantCourt(palier.bonusCfa)}',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: perdu ? couleurs.outline : CouleursDefis.prix(context),
              decoration: perdu ? TextDecoration.lineThrough : null,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pastille sur les tuiles produit
// ─────────────────────────────────────────────────────────────────────────────

/// Ajoute « 🔥 3 » en haut à droite d'une tuile si le produit fait avancer un
/// défi en cours (le nombre = ventes qui manquent).
class PastilleDefi extends ConsumerWidget {
  const PastilleDefi({super.key, required this.produitId, required this.child});

  final String produitId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defi = ref.watch(produitsEnDefiProvider.select((m) => m[produitId]));
    if (defi == null) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: -6,
          right: -4,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: CouleursDefis.enCours,
                borderRadius: BorderRadius.circular(12),
                border: const Border(bottom: BorderSide(color: CouleursDefis.enCoursFonce, width: 2)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.local_fire_department_rounded, size: 14, color: Colors.white),
                  const SizedBox(width: 2),
                  Text(
                    'Défi ${defi.restantProchain}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Défi réussi : coffre à collecter
// ─────────────────────────────────────────────────────────────────────────────

/// Fenêtre de victoire. Renvoie quand la serveuse a touché « Collecter ».
Future<void> afficherDefiReussi(BuildContext context, Defi defi) {
  HapticFeedback.heavyImpact();
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DialogueVictoire(defi: defi),
  );
}

class _DialogueVictoire extends StatefulWidget {
  const _DialogueVictoire({required this.defi});
  final Defi defi;

  @override
  State<_DialogueVictoire> createState() => _DialogueVictoireState();
}

class _DialogueVictoireState extends State<_DialogueVictoire> with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _ouvert = false;

  /// Objectif final (sinon un palier intermédiaire).
  bool get _final => widget.defi.aCollecterSeuil == null || widget.defi.aCollecterSeuil! >= widget.defi.quantite;

  @override
  void initState() {
    super.initState();
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.defi;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 130,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (_ouvert) const Positioned.fill(child: _Etincelles()),
                  ScaleTransition(
                    scale: CurvedAnimation(parent: _ctrl, curve: Curves.elasticOut),
                    child: CoffreDefis(ouvert: _ouvert, taille: 96),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(_final ? 'Défi réussi !' : 'Palier atteint !',
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
              _final
                  ? '${d.quantite} ${d.nomProduits} vendus.'
                  : '${d.aCollecterSeuil ?? d.vendus} ${d.nomProduits} vendus. Prochain gain à ${d.prochainPalier?.seuil ?? d.quantite} !',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(
                _ouvert ? '+${montantCourt(d.aCollecterCfa > 0 ? d.aCollecterCfa : d.bonusCfa)}' : 'Ouvrez le coffre',
                key: ValueKey(_ouvert),
                style: TextStyle(
                  fontSize: _ouvert ? 34 : 18,
                  fontWeight: FontWeight.w900,
                  color: CouleursDefis.prix(context),
                ),
              ),
            ),
            if (_ouvert)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('ajoutés à votre pourboire', textAlign: TextAlign.center),
              ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: CouleursDefis.reussi,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                onPressed: () {
                  if (!_ouvert) {
                    HapticFeedback.heavyImpact();
                    setState(() => _ouvert = true);
                    _ctrl.forward(from: 0.4);
                  } else {
                    Navigator.of(context).pop();
                  }
                },
                child: Text(_ouvert ? 'Continuer à vendre' : 'Collecter'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Petites étoiles qui jaillissent du coffre.
class _Etincelles extends StatefulWidget {
  const _Etincelles();

  @override
  State<_Etincelles> createState() => _EtincellesState();
}

class _EtincellesState extends State<_Etincelles> with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..forward();
  final _angles = List.generate(14, (i) => i * 2 * math.pi / 14 + (i.isEven ? 0.12 : -0.1));

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) {
          final t = Curves.easeOutCubic.transform(_ctrl.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              for (var i = 0; i < _angles.length; i++)
                Transform.translate(
                  offset: Offset(math.cos(_angles[i]) * 70 * t, math.sin(_angles[i]) * 55 * t - 10 * t),
                  child: Opacity(
                    opacity: (1 - _ctrl.value).clamp(0, 1),
                    child: Icon(
                      i.isEven ? Icons.star_rounded : Icons.circle,
                      size: i.isEven ? 18 : 8,
                      color: i % 3 == 0 ? CouleursDefis.or : (i.isEven ? CouleursDefis.gain : CouleursDefis.enCours),
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

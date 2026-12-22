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

/// Couleurs d'un bouton du chemin : face et relief (dessous plus foncé).
class CouleursNoeud {
  const CouleursNoeud(this.face, this.relief, this.icone);
  final Color face;
  final Color relief;
  final Color icone;

  static const vert = CouleursNoeud(Color(0xFF58CC02), Color(0xFF46A302), Colors.white);
  static const or = CouleursNoeud(Color(0xFFFFC800), Color(0xFFE0A100), Color(0xFF8A5A00));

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
      EtatDefi.aVenir => Icons.lock_rounded,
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
                  color: const Color(0xFF58CC02),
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
    final bande = ouvert ? const Color(0xFFFFC800) : gris.face;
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
                  borderRadius: BorderRadius.vertical(top: Radius.circular(w * 0.22), bottom: Radius.circular(w * 0.05)),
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
              decoration: BoxDecoration(color: bande, shape: BoxShape.circle, border: Border.all(color: corps, width: 2)),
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
      EtatDefi.reussi => 'Gagné : ${montantCourt(d.bonusCfa)} ajoutés à votre pourboire',
      EtatDefi.enCours => '${phraseRestant(d)} · reste ${_compteARebours(d.fin.difference(maintenant))}',
      EtatDefi.aVenir => 'Commence à ${heure(d.debut)} · ${montantCourt(d.bonusCfa)} à gagner',
      EtatDefi.pris => 'Gagné par ${d.gagnante}',
      EtatDefi.manque => 'Terminé à ${heure(d.fin)} · ${d.vendus}/${d.quantite}',
      EtatDefi.arrete => 'Arrêté par le gérant',
    };

// ─────────────────────────────────────────────────────────────────────────────
// Bandeau compact sur les écrans de la serveuse
// ─────────────────────────────────────────────────────────────────────────────

/// Mini chemin du jour + rappel du défi en cours. Rien si aucun défi.
class BandeauDefis extends ConsumerWidget {
  const BandeauDefis({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defis = ref.watch(mesDefisProvider).valueOrNull;
    if (defis == null || !defis.eligible || defis.chemin.isEmpty) return const SizedBox.shrink();
    final maintenant = ref.watch(maintenantDefisProvider);
    final chemin = defis.chemin;
    final enAvant = defis.enAvant(maintenant);
    final tousGagnes = chemin.every((d) => d.gagne);
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final etatAvant = enAvant?.etat(maintenant);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Material(
        color: couleurs.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: etatAvant == EtatDefi.enCours ? const Color(0xFFFFC800) : couleurs.outlineVariant,
            width: etatAvant == EtatDefi.enCours ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => ouvrirCheminDefis(context),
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
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF46A302)),
                        ),
                      ],
                    ),
                    Icon(Icons.chevron_right, color: couleurs.onSurfaceVariant),
                  ],
                ),
                if (enAvant != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    phraseEtat(enAvant, etatAvant!, maintenant),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: couleurs.onSurface),
                  ),
                  if (etatAvant == EtatDefi.enCours) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: enAvant.progression),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, __) => LinearProgressIndicator(
                          value: v,
                          minHeight: 8,
                          color: const Color(0xFF58CC02),
                          backgroundColor: CouleursNoeud.gris(theme.brightness).face,
                        ),
                      ),
                    ),
                  ],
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
          color: fait ? const Color(0xFF58CC02) : CouleursNoeud.gris(Theme.of(context).brightness).face,
          borderRadius: BorderRadius.circular(2),
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Page plein écran : le chemin
// ─────────────────────────────────────────────────────────────────────────────

Future<void> ouvrirCheminDefis(BuildContext context) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PageCheminDefis(), fullscreenDialog: true),
    );

class PageCheminDefis extends ConsumerWidget {
  const PageCheminDefis({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defis = ref.watch(mesDefisProvider).valueOrNull ?? MesDefis.vide;
    final maintenant = ref.watch(maintenantDefisProvider);
    final chemin = defis.chemin;
    final tousGagnes = chemin.isNotEmpty && chemin.every((d) => d.gagne);
    final couleurs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Mes défis du jour')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(mesDefisProvider.notifier).rafraichir(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _EnTete(defis: defis, maintenant: maintenant),
            const SizedBox(height: 24),
            if (chemin.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Pas de défi pour le moment. Votre gérant peut en lancer à tout moment : ils apparaîtront ici.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: couleurs.onSurfaceVariant),
                ),
              ),
            for (var i = 0; i < chemin.length; i++)
              _EtapeChemin(
                defi: chemin[i],
                etat: chemin[i].etat(maintenant),
                decalage: math.sin(i * 0.95) * 70,
                maintenant: maintenant,
              ),
            if (chemin.isNotEmpty)
              Transform.translate(
                offset: Offset(math.sin(chemin.length * 0.95) * 70, 0),
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    CoffreDefis(ouvert: tousGagnes, taille: 72),
                    const SizedBox(height: 8),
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
        color: const Color(0xFF58CC02),
        borderRadius: BorderRadius.circular(18),
        border: const Border(bottom: BorderSide(color: Color(0xFF46A302), width: 5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('BONUS GAGNÉS AUJOURD\'HUI',
                    style: TextStyle(color: Color(0xFFD7FFB8), fontWeight: FontWeight.w800, fontSize: 12)),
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
  const _EtapeChemin({required this.defi, required this.etat, required this.decalage, required this.maintenant});

  final Defi defi;
  final EtatDefi etat;
  final double decalage;
  final DateTime maintenant;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final actif = etat == EtatDefi.enCours;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Transform.translate(
        offset: Offset(decalage, 0),
        child: Column(
          children: [
            NoeudDefi(
              defi: defi,
              etat: etat,
              taille: actif ? 78 : 64,
              onTap: () => _detail(context),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Column(
                children: [
                  Text(
                    '${defi.vendus.clamp(0, defi.quantite)}/${defi.quantite} ${defi.nomProduits}',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800, color: couleurs.onSurface),
                  ),
                  Text(
                    '${heure(defi.debut)}–${heure(defi.fin)} · ${montantCourt(defi.bonusCfa)}',
                    style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant),
                  ),
                  if (actif)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        defi.restant == 1 ? 'Plus qu\'une vente !' : 'Plus que ${defi.restant}',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFE0A100)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _detail(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${defi.quantite} ${defi.nomProduits}',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(phraseEtat(defi, etat, maintenant), style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              _Ligne(Icons.schedule, 'De ${heure(defi.debut)} à ${heure(defi.fin)}'),
              _Ligne(Icons.payments_outlined, 'Bonus : ${montantCourt(defi.bonusCfa)}, versé dans votre pourboire'),
              _Ligne(Icons.flag_outlined, defi.mode.libelle),
              _Ligne(Icons.restaurant_menu, 'Produits qui comptent : ${defi.produits.map((p) => p.nom).join(', ')}'),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: defi.progression,
                  minHeight: 10,
                  color: const Color(0xFF58CC02),
                  backgroundColor: couleurs.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 4),
              Text('${defi.vendus} vendus sur ${defi.quantite}', style: TextStyle(color: couleurs.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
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
                color: const Color(0xFFFFC800),
                borderRadius: BorderRadius.circular(12),
                border: const Border(bottom: BorderSide(color: Color(0xFFE0A100), width: 2)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.local_fire_department_rounded, size: 14, color: Color(0xFF8A5A00)),
                  const SizedBox(width: 2),
                  Text(
                    'Défi ${defi.restant}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF8A5A00)),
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
            const Text('Défi réussi !', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
              '${d.quantite} ${d.nomProduits} vendus. ',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(
                _ouvert ? '+${montantCourt(d.bonusCfa)}' : 'Ouvrez le coffre',
                key: ValueKey(_ouvert),
                style: TextStyle(
                  fontSize: _ouvert ? 34 : 18,
                  fontWeight: FontWeight.w900,
                  color: const Color(0xFF46A302),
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
                  backgroundColor: const Color(0xFF58CC02),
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
                      color: i % 3 == 0 ? const Color(0xFFFFC800) : const Color(0xFF58CC02),
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

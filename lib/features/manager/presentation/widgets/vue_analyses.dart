import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../domain/entities/analyses.dart';
import '../../domain/entities/benefices_entities.dart';
import '../controllers/manager_providers.dart';

final _jour = DateFormat('dd/MM/yyyy');
final _jourHeure = DateFormat('dd/MM HH:mm');

// Palette catégorielle des modes de règlement (validée : bande de clarté,
// séparation daltonisme, contraste sur #121215). Ordre fixe par mode.
const _couleursModes = {
  'espece': Color(0xFF0891B2),
  'mobile_money': Color(0xFFD97706),
  'carte': Color(0xFF8B5CF6),
};
const _libellesModes = {'espece': 'Espèces', 'mobile_money': 'Mobile Money', 'carte': 'Carte bancaire'};

// Barres de volume : une seule teinte (cyan) ; pics d'affluence en ambre.
const _barre = Color(0xFF0891B2);
const _pic = Color(0xFFD97706);

// Médailles des podiums.
const _or = Color(0xFFF5C542);
const _argent = Color(0xFFC0C7D1);
const _bronze = Color(0xFFCD7F32);

/// Module Business Intelligence (manager, admin).
class VueAnalyses extends ConsumerWidget {
  const VueAnalyses({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final analyses = ref.watch(analysesProvider);
    final totaux = ref.watch(totauxFinanciersProvider);
    return Column(
      children: [
        // ── KPI bénéfices + achats (Jour / Mois / Année) ────────────────
        _SectionTotauxFinanciers(totaux: totaux),
        // ── Filtre temporel + étiquette période ─────────────────────────
        const _BarrePeriode(),
        Expanded(
          child: RefreshIndicator(
            color: Neon.cyan,
            onRefresh: () => Future.wait([
              ref.refresh(analysesProvider.future),
              ref.refresh(analyseBeneficesAnalysesProvider.future),
              ref.refresh(totauxFinanciersProvider.future),
            ]),
            child: analyses.when(
              skipLoadingOnReload: true,
              skipLoadingOnRefresh: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ListView(children: [
                Padding(padding: const EdgeInsets.all(32), child: Text('$e', textAlign: TextAlign.center)),
              ]),
              data: (a) => _Contenu(a),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Période
// ---------------------------------------------------------------------------

class _BarrePeriode extends ConsumerWidget {
  const _BarrePeriode();

  Future<void> _choisir(BuildContext context, WidgetRef ref, TypePeriode type) async {
    final maintenant = DateTime.now();
    if (type != TypePeriode.personnalisee) {
      ref.read(periodeAnalyseProvider.notifier).state = PeriodeAnalyse.pour(type, maintenant);
      return;
    }
    final actuelle = ref.read(periodeAnalyseProvider);
    final plage = await showDateRangePicker(
      context: context,
      firstDate: maintenant.subtract(const Duration(days: 399)),
      lastDate: maintenant,
      initialDateRange: DateTimeRange(
        start: actuelle.debut,
        end: actuelle.fin.subtract(const Duration(days: 1)).isAfter(maintenant)
            ? maintenant
            : actuelle.fin.subtract(const Duration(days: 1)),
      ),
      helpText: 'Période à analyser',
      saveText: 'Analyser',
    );
    if (plage == null) return;
    ref.read(periodeAnalyseProvider.notifier).state =
        PeriodeAnalyse.pour(TypePeriode.personnalisee, maintenant, du: plage.start, au: plage.end);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(periodeAnalyseProvider);
    final dernierJour = p.fin.subtract(const Duration(days: 1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            children: [
              for (final t in TypePeriode.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(t.libelle),
                    avatar: t == TypePeriode.personnalisee ? const Icon(Icons.date_range, size: 16) : null,
                    selected: p.type == t,
                    showCheckmark: false,
                    onSelected: (_) => _choisir(context, ref, t),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(
            _jour.format(p.debut) == _jour.format(dernierJour)
                ? 'Le ${_jour.format(p.debut)}'
                : 'Du ${_jour.format(p.debut)} au ${_jour.format(dernierJour)}',
            key: const ValueKey('periode-analyse'),
            style: const TextStyle(fontSize: 12, color: Neon.gris),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Contenu
// ---------------------------------------------------------------------------

class _Contenu extends StatelessWidget {
  const _Contenu(this.a);

  final Analyses a;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final large = c.maxWidth >= 900;
      Widget duo(Widget g, Widget d) => large
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: g),
              const SizedBox(width: 12),
              Expanded(child: d),
            ])
          : Column(children: [g, const SizedBox(height: 12), d]);

      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _Kpis(a),
          const SizedBox(height: 12),
          const _SectionRentabiliteCategories(),
          const SizedBox(height: 12),
          duo(_TopGlobal(a), _Personnel(a)),
          const SizedBox(height: 12),
          _TopParActivite(a),
          const SizedBox(height: 12),
          _HeuresDePointe(a),
          const SizedBox(height: 12),
          duo(_Modes(a), _Zones(a)),
          const SizedBox(height: 12),
          _Annulations(a),
        ],
      );
    });
  }
}

class _Carte extends StatelessWidget {
  const _Carte({required this.titre, required this.child, this.sousTitre, this.icone});

  final String titre;
  final String? sousTitre;
  final IconData? icone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Neon.carte,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Neon.bordure),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icone != null) ...[Icon(icone, size: 18, color: Neon.cyan), const SizedBox(width: 8)],
              Expanded(
                child: Text(titre, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Neon.texte)),
              ),
            ],
          ),
          if (sousTitre != null) ...[
            const SizedBox(height: 2),
            Text(sousTitre!, style: const TextStyle(fontSize: 12, color: Neon.gris)),
          ],
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

const _vide = Padding(
  padding: EdgeInsets.symmetric(vertical: 8),
  child: Text('Aucune donnée sur cette période.', style: TextStyle(color: Neon.gris)),
);

// ---------------------------------------------------------------------------
// Indicateurs
// ---------------------------------------------------------------------------

class _Kpis extends StatelessWidget {
  const _Kpis(this.a);

  final Analyses a;

  @override
  Widget build(BuildContext context) {
    final cartes = [
      ('Chiffre d’affaires', Fcfa.formater(a.ca), 'hors annulations', Neon.cyan),
      ('Commandes', '${a.nbCommandes}', '${a.nbAnnulees} annulée${a.nbAnnulees > 1 ? 's' : ''}', Neon.cyan),
      ('Ticket moyen', Fcfa.formater(a.ticketMoyen), 'par commande', Neon.cyan),
      ('Encaissé', Fcfa.formater(a.encaisse), 'sur la période', Neon.emeraude),
    ];
    return LayoutBuilder(builder: (context, c) {
      final colonnes = c.maxWidth >= 840 ? 4 : 2;
      final largeur = (c.maxWidth - 12 * (colonnes - 1)) / colonnes;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final (titre, valeur, detail, accent) in cartes)
            Container(
              width: largeur,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Color.alphaBlend(accent.withValues(alpha: 0.05), Neon.carte),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Neon.bordure),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titre, style: const TextStyle(fontSize: 11, letterSpacing: 0.5, color: Neon.gris)),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      valeur,
                      style: Neon.chiffres.copyWith(fontSize: 20, fontWeight: FontWeight.w700, color: accent),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(detail, style: const TextStyle(fontSize: 11, color: Neon.gris)),
                ],
              ),
            ),
        ],
      );
    });
  }
}

// ---------------------------------------------------------------------------
// Classements (produits, personnel)
// ---------------------------------------------------------------------------

/// Médaille : or / argent / bronze pour le podium, rang en chiffre ensuite.
class _Rang extends StatelessWidget {
  const _Rang(this.rang);

  final int rang;

  @override
  Widget build(BuildContext context) {
    final couleur = switch (rang) { 1 => _or, 2 => _argent, 3 => _bronze, _ => null };
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: couleur?.withValues(alpha: 0.18) ?? Neon.carteHaute,
        border: Border.all(color: couleur ?? Neon.bordure, width: couleur == null ? 1 : 1.5),
        boxShadow: couleur == null ? null : [BoxShadow(color: couleur.withValues(alpha: 0.35), blurRadius: 10)],
      ),
      child: couleur == null
          ? Text('$rang', style: Neon.chiffres.copyWith(fontSize: 12, color: Neon.gris))
          : Icon(Icons.emoji_events, size: 16, color: couleur),
    );
  }
}

/// Ligne de classement : rang, libellé, détail, valeur, barre de part.
class _LigneClassement extends StatelessWidget {
  const _LigneClassement({
    required this.rang,
    required this.titre,
    required this.detail,
    required this.valeur,
    required this.part,
  });

  final int rang;
  final String titre;
  final String detail;
  final String valeur;

  /// 0..1 : longueur de la barre (relative au premier du classement).
  final double part;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          _Rang(rang),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        titre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: rang <= 3 ? FontWeight.w700 : FontWeight.w500,
                          color: Neon.texte,
                        ),
                      ),
                    ),
                    Text(valeur,
                        style: Neon.chiffres.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: Neon.texte)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(detail, style: const TextStyle(fontSize: 11.5, color: Neon.gris)),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: Stack(
                    children: [
                      Container(height: 4, color: Neon.bordure),
                      FractionallySizedBox(
                        widthFactor: part.clamp(0.0, 1.0),
                        child: Container(height: 4, color: _barre),
                      ),
                    ],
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

class _TopGlobal extends StatelessWidget {
  const _TopGlobal(this.a);

  final Analyses a;

  @override
  Widget build(BuildContext context) {
    final top = a.topGlobal(10);
    final max = top.isEmpty ? 1 : top.first.quantite;
    return _Carte(
      titre: 'Meilleurs produits',
      sousTitre: 'Toutes activités confondues · ${a.volumeTotal} articles vendus',
      icone: Icons.leaderboard_outlined,
      child: top.isEmpty
          ? _vide
          : Column(
              children: [
                for (var i = 0; i < top.length; i++)
                  _LigneClassement(
                    rang: i + 1,
                    titre: top[i].produit,
                    detail: '${top[i].activite} · ${top[i].quantite} vendus · '
                        '${(a.partVolume(top[i]) * 100).toStringAsFixed(1).replaceAll('.', ',')} % du volume',
                    valeur: Fcfa.formater(top[i].ca),
                    part: top[i].quantite / max,
                  ),
              ],
            ),
    );
  }
}

class _TopParActivite extends StatelessWidget {
  const _TopParActivite(this.a);

  final Analyses a;

  @override
  Widget build(BuildContext context) {
    final groupes = a.topParActivite(5);
    return _Carte(
      titre: 'Tops par activité',
      sousTitre: 'Les 5 produits les plus vendus de chaque rayon',
      icone: Icons.category_outlined,
      child: groupes.isEmpty
          ? _vide
          : LayoutBuilder(builder: (context, c) {
              final colonnes = c.maxWidth >= 840 ? 2 : 1;
              final largeur = (c.maxWidth - 16 * (colonnes - 1)) / colonnes;
              return Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  for (final e in groupes.entries)
                    SizedBox(
                      width: largeur,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10, top: 4),
                            child: Text(
                              e.key,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4,
                                color: Neon.cyan,
                              ),
                            ),
                          ),
                          for (var i = 0; i < e.value.length; i++)
                            _LigneClassement(
                              rang: i + 1,
                              titre: e.value[i].produit,
                              detail: '${e.value[i].quantite} vendus · '
                                  '${(a.partVolume(e.value[i]) * 100).toStringAsFixed(1).replaceAll('.', ',')} % du volume',
                              valeur: Fcfa.formater(e.value[i].ca),
                              part: e.value[i].quantite / e.value.first.quantite,
                            ),
                        ],
                      ),
                    ),
                ],
              );
            }),
    );
  }
}

enum _Critere { ca, commandes, ticket }

class _Personnel extends StatefulWidget {
  const _Personnel(this.a);

  final Analyses a;

  @override
  State<_Personnel> createState() => _PersonnelState();
}

class _PersonnelState extends State<_Personnel> {
  _Critere _critere = _Critere.ca;

  int _valeur(MembreAnalyse m) => switch (_critere) {
        _Critere.ca => m.ca,
        _Critere.commandes => m.nbCommandes,
        _Critere.ticket => m.ticketMoyen,
      };

  @override
  Widget build(BuildContext context) {
    final liste = [...widget.a.personnel]..sort((a, b) => _valeur(b).compareTo(_valeur(a)));
    final max = liste.isEmpty ? 1 : math.max(1, _valeur(liste.first));
    return _Carte(
      titre: 'Performance des équipes',
      sousTitre: 'Classement du personnel qui a pris les commandes',
      icone: Icons.groups_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<_Critere>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: _Critere.ca, label: Text('CA')),
              ButtonSegment(value: _Critere.commandes, label: Text('Commandes')),
              ButtonSegment(value: _Critere.ticket, label: Text('Ticket moyen')),
            ],
            selected: {_critere},
            onSelectionChanged: (s) => setState(() => _critere = s.first),
          ),
          const SizedBox(height: 14),
          if (liste.isEmpty)
            _vide
          else
            for (var i = 0; i < liste.length; i++)
              _LigneClassement(
                rang: i + 1,
                titre: liste[i].nom,
                detail: '${RoleEmploye.depuisBase(liste[i].role).libelle} · '
                    '${liste[i].nbCommandes} commande${liste[i].nbCommandes > 1 ? 's' : ''} · '
                    'ticket ${Fcfa.formater(liste[i].ticketMoyen)}',
                valeur: switch (_critere) {
                  _Critere.commandes => '${liste[i].nbCommandes} cmd',
                  _Critere.ticket => Fcfa.formater(liste[i].ticketMoyen),
                  _Critere.ca => Fcfa.formater(liste[i].ca),
                },
                part: _valeur(liste[i]) / max,
              ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Heures de pointe
// ---------------------------------------------------------------------------

class _HeuresDePointe extends StatelessWidget {
  const _HeuresDePointe(this.a);

  final Analyses a;

  @override
  Widget build(BuildContext context) {
    final affluence = a.affluence();
    final actifs = affluence.where((x) => x.nb > 0).toList();
    final pics = a.pics(2);
    final picsIds = pics.map((p) => p.demiHeure).toSet();

    return _Carte(
      titre: 'Heures de pointe',
      sousTitre: 'Commandes par demi-heure (tous les jours de la période)',
      icone: Icons.schedule,
      child: actifs.isEmpty
          ? _vide
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  pics.length == 1
                      ? 'Pic à ${pics.first.libelle}'
                      : 'Pics à ${pics.map((p) => p.libelle).join(' et ')}',
                  key: const ValueKey('pics-affluence'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Neon.texte),
                ),
                const SizedBox(height: 14),
                LayoutBuilder(builder: (context, c) {
                  // Plage affichée : du premier au dernier créneau actif (±1).
                  final debut = math.max(0, actifs.first.demiHeure - 1);
                  final fin = math.min(47, actifs.last.demiHeure + 1);
                  final visibles = affluence.sublist(debut, fin + 1);
                  final max = visibles.fold<int>(1, (m, x) => math.max(m, x.nb));
                  const hauteur = 140.0;
                  return Column(
                    children: [
                      SizedBox(
                        height: hauteur,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final x in visibles)
                              Expanded(
                                child: Tooltip(
                                  message: '${x.libelle}–${formaterDemiHeure(x.demiHeure + 1)} : '
                                      '${x.nb} commande${x.nb > 1 ? 's' : ''} · ${Fcfa.formater(x.ca)}',
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(horizontal: 1),
                                    height: x.nb == 0 ? 0 : math.max(3, hauteur * x.nb / max),
                                    decoration: BoxDecoration(
                                      color: picsIds.contains(x.demiHeure) ? _pic : _barre,
                                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(height: 1, color: Neon.bordure),
                      const SizedBox(height: 4),
                      // Axe : une étiquette par heure paire
                      Row(
                        children: [
                          for (final x in visibles)
                            Expanded(
                              child: x.demiHeure % 4 == 0
                                  ? Text(
                                      '${x.demiHeure ~/ 2}h',
                                      maxLines: 1,
                                      overflow: TextOverflow.visible,
                                      softWrap: false,
                                      style: const TextStyle(fontSize: 10, color: Neon.gris),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                        ],
                      ),
                    ],
                  );
                }),
                const SizedBox(height: 10),
                const Wrap(
                  spacing: 16,
                  children: [
                    _Pastille(couleur: _barre, texte: 'Commandes'),
                    _Pastille(couleur: _pic, texte: 'Heures de pointe'),
                  ],
                ),
              ],
            ),
    );
  }
}

class _Pastille extends StatelessWidget {
  const _Pastille({required this.couleur, required this.texte});

  final Color couleur;
  final String texte;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: couleur, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 6),
        Text(texte, style: const TextStyle(fontSize: 12, color: Neon.gris)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Modes de règlement (anneau)
// ---------------------------------------------------------------------------

class _Modes extends StatelessWidget {
  const _Modes(this.a);

  final Analyses a;

  @override
  Widget build(BuildContext context) {
    final total = a.totalModes;
    // Ordre fixe (identité stable des couleurs), modes absents masqués.
    final ordre = ['espece', 'mobile_money', 'carte'];
    final modes = [
      for (final code in ordre) ...a.modes.where((m) => m.mode == code),
      ...a.modes.where((m) => !ordre.contains(m.mode)),
    ];
    return _Carte(
      titre: 'Modes de règlement',
      sousTitre: 'Part des montants encaissés',
      icone: Icons.payments_outlined,
      child: total == 0
          ? _vide
          : Row(
              children: [
                SizedBox.square(
                  dimension: 130,
                  child: CustomPaint(
                    painter: _Anneau([
                      for (final m in modes) (m.montant / total, _couleursModes[m.mode] ?? Neon.gris),
                    ]),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Encaissé', style: TextStyle(fontSize: 10, color: Neon.gris)),
                          FittedBox(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 26),
                              child: Text(
                                Fcfa.formater(total),
                                style: Neon.chiffres.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: Neon.texte),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final m in modes)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: _couleursModes[m.mode] ?? Neon.gris,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_libellesModes[m.mode] ?? 'Non précisé',
                                        style: const TextStyle(fontSize: 13, color: Neon.texte)),
                                    Text(
                                      '${Fcfa.formater(m.montant)} · ${m.nb} cmd',
                                      style: const TextStyle(fontSize: 11, color: Neon.gris),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '${(100 * m.montant / total).round()} %',
                                style: Neon.chiffres.copyWith(fontSize: 14, fontWeight: FontWeight.w700, color: Neon.texte),
                              ),
                            ],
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

/// Anneau : segments séparés par un petit espace (couleur du fond).
class _Anneau extends CustomPainter {
  _Anneau(this.parts);

  final List<(double, Color)> parts;

  @override
  void paint(Canvas canvas, Size size) {
    const epaisseur = 16.0;
    final rect = Rect.fromLTWH(epaisseur / 2, epaisseur / 2, size.width - epaisseur, size.height - epaisseur);
    final fond = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = epaisseur
      ..color = Neon.bordure;
    canvas.drawArc(rect, 0, 2 * math.pi, false, fond);
    const ecart = 0.035; // ~2 px entre segments
    var angle = -math.pi / 2;
    for (final (part, couleur) in parts) {
      final balayage = 2 * math.pi * part;
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = epaisseur
        ..color = couleur;
      canvas.drawArc(rect, angle + (parts.length > 1 ? ecart / 2 : 0),
          math.max(0.0, balayage - (parts.length > 1 ? ecart : 0)), false, p);
      angle += balayage;
    }
  }

  @override
  bool shouldRepaint(_Anneau ancien) => ancien.parts != parts;
}

// ---------------------------------------------------------------------------
// Zones / tables
// ---------------------------------------------------------------------------

class _Zones extends StatelessWidget {
  const _Zones(this.a);

  final Analyses a;

  @override
  Widget build(BuildContext context) {
    final zones = [...a.zones]..sort((x, y) => y.panierMoyen.compareTo(x.panierMoyen));
    final max = zones.isEmpty ? 1 : math.max(1, zones.first.panierMoyen);
    return _Carte(
      titre: 'Panier moyen par zone',
      sousTitre: 'Tables (si saisies) ou type de service',
      icone: Icons.table_restaurant_outlined,
      child: zones.isEmpty
          ? _vide
          : Column(
              children: [
                for (var i = 0; i < zones.length; i++)
                  _LigneClassement(
                    rang: i + 1,
                    titre: zones[i].zone,
                    detail: '${zones[i].nb} commande${zones[i].nb > 1 ? 's' : ''} · CA ${Fcfa.formater(zones[i].ca)}',
                    valeur: Fcfa.formater(zones[i].panierMoyen),
                    part: zones[i].panierMoyen / max,
                  ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Annulations et pertes
// ---------------------------------------------------------------------------

class _Annulations extends StatelessWidget {
  const _Annulations(this.a);

  final Analyses a;

  @override
  Widget build(BuildContext context) {
    return _Carte(
      titre: 'Annulations et pertes',
      sousTitre: '${a.nbAnnulees} commande${a.nbAnnulees > 1 ? 's' : ''} annulée${a.nbAnnulees > 1 ? 's' : ''} · '
          '${Fcfa.formater(a.montantAnnule)}',
      icone: Icons.block,
      child: a.annulations.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Aucune annulation sur cette période.', style: TextStyle(color: Neon.gris)),
            )
          : Column(
              children: [
                for (final x in a.annulations)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Neon.crimson.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Neon.crimson.withValues(alpha: 0.30)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          x.numero == null ? '–' : '#${x.numero}',
                          style: Neon.chiffres.copyWith(fontSize: 14, fontWeight: FontWeight.w800, color: Neon.texte),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                x.motif?.isNotEmpty == true ? '« ${x.motif} »' : 'Motif non précisé',
                                style: const TextStyle(fontSize: 13, color: Neon.texte),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${x.annuleePar == null ? 'Responsable non enregistré' : 'Annulée par ${x.annuleePar}'}'
                                '${x.emetteur == null ? '' : ' · prise par ${x.emetteur}'}'
                                ' · ${_jourHeure.format(x.annuleeLe ?? x.creeLe)}',
                                style: const TextStyle(fontSize: 11.5, color: Neon.gris),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          Fcfa.formater(x.total),
                          style: Neon.chiffres.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: Neon.texte),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
// ---------------------------------------------------------------------------
// KPI Bénéfices + Achats statiques (Jour / Mois / Année)
// ---------------------------------------------------------------------------

class _SectionTotauxFinanciers extends StatelessWidget {
  const _SectionTotauxFinanciers({required this.totaux});
  final AsyncValue<TotauxFinanciers> totaux;

  @override
  Widget build(BuildContext context) {
    return totaux.when(
      loading: () => const SizedBox(
        height: 72,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      error: (_, __) => const SizedBox.shrink(),
      data: (t) => LayoutBuilder(builder: (context, constraints) {
        final large = constraints.maxWidth >= 480;

        final colBenefice = _ColonneFinanciere(
          titre: "Bénéfice net",
          icone: Icons.trending_up,
          couleur: Neon.emeraude,
          lignes: [
            ("Aujourd'hui", t.beneficeJour),
            ('Ce mois', t.beneficeMois),
            ("Cette année", t.beneficeAnnee),
          ],
        );
        final colAchats = _ColonneFinanciere(
          titre: 'Achats',
          icone: Icons.shopping_cart_outlined,
          couleur: Neon.ambre,
          lignes: [
            ("Aujourd'hui", t.achatsJour),
            ('Ce mois', t.achatsMois),
            ("Cette année", t.achatsAnnee),
          ],
          positifNeutre: true,
        );
        final colSolde = _ColonneFinanciere(
          titre: 'Solde net',
          icone: Icons.account_balance_outlined,
          couleur: const Color(0xFF8B5CF6),
          lignes: [
            ("Aujourd'hui", t.soldeJour),
            ('Ce mois', t.soldeMois),
            ("Cette année", t.soldeAnnee),
          ],
        );

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: large
              // Écran large : 3 colonnes côte à côte
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: colBenefice),
                  const SizedBox(width: 8),
                  Expanded(child: colAchats),
                  const SizedBox(width: 8),
                  Expanded(child: colSolde),
                ])
              // Téléphone : Bénéfice + Achats en haut, Solde pleine largeur en bas
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: colBenefice),
                    const SizedBox(width: 8),
                    Expanded(child: colAchats),
                  ]),
                  const SizedBox(height: 8),
                  colSolde,
                ]),
        );
      }),
    );
  }
}

class _ColonneFinanciere extends StatelessWidget {
  const _ColonneFinanciere({
    required this.titre,
    required this.icone,
    required this.couleur,
    required this.lignes,
    this.positifNeutre = false,
  });

  final String titre;
  final IconData icone;
  final Color couleur;
  final List<(String, int)> lignes;
  final bool positifNeutre;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Neon.carte,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: couleur.withValues(alpha: 0.25)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icone, size: 12, color: couleur),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                titre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: couleur, fontSize: 10, fontWeight: FontWeight.w700),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          for (final (label, montant) in lignes)
            _LigneKpiStatique(
              label: label,
              montant: montant,
              positifNeutre: positifNeutre,
            ),
        ],
      ),
    );
  }
}

class _LigneKpiStatique extends StatelessWidget {
  const _LigneKpiStatique({
    required this.label,
    required this.montant,
    required this.positifNeutre,
  });

  final String label;
  final int montant;
  final bool positifNeutre;

  Color _couleur() {
    if (positifNeutre) return montant > 0 ? Neon.ambre : Neon.gris;
    return montant > 0 ? Neon.emeraude : montant < 0 ? Neon.crimson : Neon.gris;
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Neon.gris, fontSize: 10),
              ),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  Fcfa.formater(montant),
                  style: TextStyle(
                      color: _couleur(), fontWeight: FontWeight.w700, fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      );
}

// ---------------------------------------------------------------------------
// Rentabilité par activité (CA vs Achats liés) — suit le filtre de la page
// ---------------------------------------------------------------------------

class _SectionRentabiliteCategories extends ConsumerWidget {
  const _SectionRentabiliteCategories();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final benefices = ref.watch(analyseBeneficesAnalysesProvider);

    return _Carte(
      titre: "Rentabilité par activité",
      sousTitre: "CA  ·  Achats liés  ·  Bénéfice net  ·  Marge",
      icone: Icons.donut_small_outlined,
      child: benefices.when(
        skipLoadingOnReload: true,
        loading: () => const SizedBox(
          height: 60,
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
        error: (e, _) => Text('$e', style: const TextStyle(color: Neon.crimson, fontSize: 12)),
        data: (analyse) {
          if (analyse.parCategorie.isEmpty) return _vide;
          final caTotal = analyse.resume.caTotal;
          return Column(
            children: [
              for (final cat in analyse.parCategorie)
                _LigneRentabiliteCat(cat: cat, caTotal: caTotal),
              if (analyse.resume.aucunPrixAchat)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Row(children: [
                    Icon(Icons.warning_amber_outlined, color: Neon.ambre, size: 14),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        "Saisissez les prix d'achat dans le catalogue pour voir les bénéfices.",
                        style: TextStyle(color: Neon.ambre, fontSize: 11),
                      ),
                    ),
                  ]),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _LigneRentabiliteCat extends StatelessWidget {
  const _LigneRentabiliteCat({required this.cat, required this.caTotal});
  final BeneficeCategorie cat;
  final int caTotal;

  Color get _couleurBenefice =>
      cat.benefice > 0 ? Neon.emeraude : cat.benefice < 0 ? Neon.crimson : Neon.gris;

  @override
  Widget build(BuildContext context) {
    final couleur = _couleurBenefice;
    final partCA = caTotal > 0 ? cat.ca / caTotal : 0.0;
    final partCout = cat.ca > 0 ? (cat.cout / cat.ca).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                cat.categorie,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
            Text(
              Fcfa.formater(cat.benefice),
              style: TextStyle(color: couleur, fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: couleur.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${cat.margePct} %',
                style: TextStyle(color: couleur, fontSize: 10, fontWeight: FontWeight.w700),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Stack(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: partCA.clamp(0.0, 1.0),
                minHeight: 7,
                backgroundColor: Neon.bordure,
                valueColor: const AlwaysStoppedAnimation(Neon.cyan),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (partCout * partCA).clamp(0.0, 1.0),
                minHeight: 7,
                backgroundColor: Colors.transparent,
                valueColor: AlwaysStoppedAnimation(Neon.ambre.withValues(alpha: 0.75)),
              ),
            ),
          ]),
          const SizedBox(height: 5),
          Row(children: [
            _PuceInfo(label: 'CA', valeur: Fcfa.formater(cat.ca), couleur: Neon.cyan),
            const SizedBox(width: 14),
            _PuceInfo(label: 'Achats liés', valeur: Fcfa.formater(cat.cout), couleur: Neon.ambre),
            const Spacer(),
            Text(
              '${(partCA * 100).round()} % du CA total',
              style: const TextStyle(color: Neon.gris, fontSize: 10),
            ),
          ]),
        ],
      ),
    );
  }
}

class _PuceInfo extends StatelessWidget {
  const _PuceInfo({required this.label, required this.valeur, required this.couleur});
  final String label;
  final String valeur;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
          width: 7, height: 7,
          decoration: BoxDecoration(color: couleur, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          '$label $valeur',
          style: TextStyle(color: couleur, fontSize: 10, fontWeight: FontWeight.w600),
        ),
      ]);
}

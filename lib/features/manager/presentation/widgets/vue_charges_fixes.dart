import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../domain/entities/charges_fixes_entities.dart';
import '../controllers/manager_providers.dart';

class VueChargesFixes extends ConsumerWidget {
  const VueChargesFixes({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(statsChargesFixesProvider);

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _ouvrirFormulaire(context, ref, null),
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle charge'),
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualiser',
            onPressed: () => ref.invalidate(statsChargesFixesProvider),
          ),
        ]),
      ),
      Expanded(
        child: stats.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (s) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(statsChargesFixesProvider),
            child: _Contenu(stats: s, onEditer: (c) => _ouvrirFormulaire(context, ref, c)),
          ),
        ),
      ),
    ]);
  }

  void _ouvrirFormulaire(BuildContext context, WidgetRef ref, CouvertureCharge? charge) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _FormulaireCharge(charge: charge),
    );
  }
}

// ---------------------------------------------------------------------------
// Contenu principal
// ---------------------------------------------------------------------------

class _Contenu extends StatelessWidget {
  const _Contenu({required this.stats, required this.onEditer});

  final StatsChargesFixes stats;
  final void Function(CouvertureCharge?) onEditer;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        _CarteSommaire(stats: stats),
        if (stats.parCharge.isNotEmpty) ...[
          const SizedBox(height: 12),
          _BulleIntelligente(stats: stats),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Charges (par ordre de priorité)',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(color: Neon.gris),
            ),
          ),
          for (final c in stats.parCharge)
            _CarteCharge(
              charge: c,
              stats: stats,
              onEditer: () => onEditer(c),
            ),
        ] else
          const Padding(
            padding: EdgeInsets.only(top: 48),
            child: Column(children: [
              Icon(Icons.account_balance_wallet_outlined, size: 64, color: Neon.gris),
              SizedBox(height: 12),
              Text('Aucune charge enregistrée',
                  style: TextStyle(color: Neon.gris, fontSize: 16)),
              SizedBox(height: 4),
              Text(
                'Appuyez sur « Nouvelle charge » pour commencer.',
                style: TextStyle(color: Neon.gris, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ]),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Carte sommaire (totaux + jauge circulaire)
// ---------------------------------------------------------------------------

class _CarteSommaire extends StatelessWidget {
  const _CarteSommaire({required this.stats});

  final StatsChargesFixes stats;

  @override
  Widget build(BuildContext context) {
    final pct = stats.couvertureGlobalePct;
    final couleur = pct >= 100
        ? Neon.emeraude
        : pct >= 60
            ? const Color(0xFF0891B2)
            : pct >= 30
                ? Neon.ambre
                : Neon.crimson;

    return Card(
      color: Neon.carte,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          // Jauge circulaire
          SizedBox(
            width: 72,
            height: 72,
            child: CustomPaint(
              painter: _JaugeCirculaire(fraction: pct / 100, couleur: couleur),
              child: Center(
                child: Text(
                  '$pct%',
                  style: TextStyle(
                    color: couleur,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text(
                'Couverture du mois',
                style: TextStyle(color: Neon.gris, fontSize: 12),
              ),
              const SizedBox(height: 8),
              _LigneInfo(
                label: 'Total charges',
                valeur: Fcfa.formater(stats.totalCharges),
                couleur: Neon.texte,
              ),
              const SizedBox(height: 4),
              _LigneInfo(
                label: 'CA encaissé',
                valeur: Fcfa.formater(stats.caMois),
                couleur: couleur,
              ),
              const SizedBox(height: 4),
              _LigneInfo(
                label: 'Moy. / jour',
                valeur: Fcfa.formater(stats.moyenneJour),
                couleur: Neon.gris,
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _LigneInfo extends StatelessWidget {
  const _LigneInfo({required this.label, required this.valeur, required this.couleur});

  final String label;
  final String valeur;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Flexible(
        child: Text(label,
            style: const TextStyle(color: Neon.gris, fontSize: 12),
            overflow: TextOverflow.ellipsis),
      ),
      const SizedBox(width: 6),
      Text(
        valeur,
        style: TextStyle(
          color: couleur,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ]);
  }
}

class _JaugeCirculaire extends CustomPainter {
  const _JaugeCirculaire({required this.fraction, required this.couleur});

  final double fraction;
  final Color couleur;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(cx, cy) - 5;
    const epaisseur = 6.0;

    final fond = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = epaisseur
      ..color = Neon.bordure;

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = epaisseur
      ..strokeCap = StrokeCap.round
      ..color = couleur;

    canvas.drawCircle(Offset(cx, cy), r, fond);
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: r),
      -math.pi / 2,
      2 * math.pi * fraction.clamp(0.0, 1.0),
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_JaugeCirculaire old) =>
      old.fraction != fraction || old.couleur != couleur;
}

// ---------------------------------------------------------------------------
// Helpers calendrier (partagés par la bulle et les cartes)
// ---------------------------------------------------------------------------

const _noMois = [
  '', 'Janvier', 'Février', 'Mars', 'Avril', 'Mai', 'Juin',
  'Juillet', 'Août', 'Septembre', 'Octobre', 'Novembre', 'Décembre',
];

/// Le "mois de gestion" : du 1er au 5 inclus, c'est encore le mois précédent.
DateTime _moisGestion() {
  final now = DateTime.now();
  if (now.day <= 5) return DateTime(now.year, now.month - 1);
  return DateTime(now.year, now.month);
}

/// Échéance fixe = le 5 du mois suivant le mois de gestion.
DateTime _echeanceCharges() {
  final mg = _moisGestion();
  return DateTime(mg.year, mg.month + 1, 5);
}

/// Nombre de jours civils entre aujourd'hui et l'échéance du 5 (inclus).
/// Retourne 0 si la date est déjà dépassée.
int _joursAvantEcheance() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final ech = _echeanceCharges();
  final echeanceJour = DateTime(ech.year, ech.month, ech.day);
  final diff = echeanceJour.difference(today).inDays;
  return diff < 0 ? 0 : diff;
}

/// Effort quotidien requis (arrondi au FCFA supérieur) pour couvrir [restant]
/// avant l'échéance. Retourne null si déjà couvert ou aucun jour restant.
int? _effortQuotidien(int restant) {
  if (restant <= 0) return null;
  final j = _joursAvantEcheance();
  if (j <= 0) return null;
  return (restant / j).ceil();
}

// ---------------------------------------------------------------------------
// Bulle intelligente (assistant contextuel mensuel)
// ---------------------------------------------------------------------------

/// Clé SharedPreferences pour les charges payées ce mois.
/// Format : `"payees_YYYY-MM"` → `Set<String>` d'IDs de charges.
String _clePaiements(DateTime mois) =>
    'payees_${mois.year}-${mois.month.toString().padLeft(2, '0')}';

class _BulleIntelligente extends ConsumerStatefulWidget {
  const _BulleIntelligente({required this.stats});
  final StatsChargesFixes stats;

  @override
  ConsumerState<_BulleIntelligente> createState() => _BulleIntelligentState();
}

class _BulleIntelligentState extends ConsumerState<_BulleIntelligente> {
  Set<String> _payees = {};

  @override
  void initState() {
    super.initState();
    _chargerPaiements();
  }

  Future<void> _chargerPaiements() async {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final liste = prefs.getStringList(_clePaiements(_moisGestion())) ?? [];
      if (mounted) setState(() => _payees = liste.toSet());
    } catch (_) {}
  }

  Future<void> _marquerPayee(String id) async {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final cle = _clePaiements(_moisGestion());
      final nouvellesPayees = {..._payees, id};
      await prefs.setStringList(cle, nouvellesPayees.toList());
      if (mounted) setState(() => _payees = nouvellesPayees);
    } catch (_) {}
  }

  Future<void> _reouvrirCharge(String id) async {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final cle = _clePaiements(_moisGestion());
      final nouvellesPayees = {..._payees}..remove(id);
      await prefs.setStringList(cle, nouvellesPayees.toList());
      if (mounted) setState(() => _payees = nouvellesPayees);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    if (stats.totalCharges == 0) return const SizedBox.shrink();

    final moisG = _moisGestion();
    final ech = _echeanceCharges();
    final joursRestants = _joursAvantEcheance();
    final nomMoisG = '${_noMois[moisG.month]} ${moisG.year}';
    final nomEcheance = '5 ${_noMois[ech.month]}';

    // Charges prêtes à payer (≥ 100 %) non encore marquées payées
    final prets = stats.parCharge
        .where((c) => c.couvert && !_payees.contains(c.id))
        .toList();
    // Charges en approche (80-99 %) non payées
    final presque = stats.parCharge
        .where((c) => !c.couvert && !_payees.contains(c.id) && c.couverturePct >= 80)
        .toList();
    // Charges non couvertes (< 80 %) non payées
    final nonCouvertes = stats.parCharge
        .where((c) => !c.couvert && !_payees.contains(c.id) && c.couverturePct < 80)
        .toList();
    // Charges déjà payées ce mois
    final dejaPays = stats.parCharge
        .where((c) => _payees.contains(c.id))
        .toList();

    final toutEstRegle = prets.isEmpty && presque.isEmpty &&
        nonCouvertes.isEmpty && dejaPays.length == stats.parCharge.length;

    return Card(
      color: Neon.carteHaute,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // En-tête
          Row(children: [
            const Text('🤖', style: TextStyle(fontSize: 16)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Assistant — $nomMoisG',
                style: const TextStyle(
                    color: Neon.cyan, fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ),
            // Pill : jours avant l'échéance du 5
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: joursRestants <= 3
                    ? Neon.crimson.withValues(alpha: 0.18)
                    : Neon.bordure,
                borderRadius: BorderRadius.circular(8),
                border: joursRestants <= 3
                    ? Border.all(color: Neon.crimson.withValues(alpha: 0.50))
                    : null,
              ),
              child: Text(
                joursRestants > 0
                    ? 'J-$joursRestants · $nomEcheance'
                    : 'Échéance passée',
                style: TextStyle(
                  color: joursRestants <= 3 ? Neon.crimson : Neon.gris,
                  fontSize: 11,
                  fontWeight: joursRestants <= 3 ? FontWeight.w700 : FontWeight.normal,
                ),
              ),
            ),
          ]),
          // Ligne d'échéance explicite
          const SizedBox(height: 6),
          Text(
            joursRestants > 0
                ? 'Il reste $joursRestants jour${joursRestants > 1 ? 's' : ''} avant l\'échéance du $nomEcheance.'
                : 'L\'échéance du $nomEcheance est dépassée.',
            style: TextStyle(
              color: joursRestants <= 3 ? Neon.crimson : Neon.gris,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, color: Neon.bordure),
          const SizedBox(height: 10),

          if (toutEstRegle) ...[
            _TuileItem(
              emoji: '🎉',
              couleur: Neon.emeraude,
              titre: 'Toutes les charges de $nomMoisG ont été payées !',
              detail: 'Excellent mois. Rien de plus à faire.',
            ),
          ] else ...[
            // 1. Prêtes à payer (100 %)
            for (final c in prets) ...[
              _TuileActionPaiement(
                charge: c,
                onPayer: () => _marquerPayee(c.id),
              ),
              const SizedBox(height: 8),
            ],

            // 2. Non couvertes (< 80 %) : effort quotidien requis
            for (final c in nonCouvertes) ...[
              _TuileEcheance(
                charge: c,
                joursRestants: joursRestants,
                nomEcheance: nomEcheance,
              ),
              const SizedBox(height: 8),
            ],

            // 3. En approche (80-99 %)
            for (final c in presque) ...[
              _TuileEcheance(
                charge: c,
                joursRestants: joursRestants,
                nomEcheance: nomEcheance,
                enApproche: true,
              ),
              const SizedBox(height: 8),
            ],

            // 4. Déjà payées (pliées)
            if (dejaPays.isNotEmpty) ...[
              const Divider(height: 1, color: Neon.bordure),
              const SizedBox(height: 6),
              Text('Payées ce mois (${dejaPays.length})',
                  style: const TextStyle(color: Neon.gris, fontSize: 11)),
              const SizedBox(height: 6),
              for (final c in dejaPays) ...[
                _TuilePayee(charge: c, onReouvrir: () => _reouvrirCharge(c.id)),
                const SizedBox(height: 4),
              ],
            ],
          ],
        ]),
      ),
    );
  }
}

/// Tuile pour une charge non couverte : montant restant + effort/jour avant le 5.
class _TuileEcheance extends StatelessWidget {
  const _TuileEcheance({
    required this.charge,
    required this.joursRestants,
    required this.nomEcheance,
    this.enApproche = false,
  });

  final CouvertureCharge charge;
  final int joursRestants;
  final String nomEcheance;
  final bool enApproche;

  @override
  Widget build(BuildContext context) {
    final couleur = enApproche ? Neon.ambre : Neon.crimson;
    final emoji = enApproche ? '⏳' : '⚡';
    final effort = _effortQuotidien(charge.montantRestant);

    final titre = enApproche
        ? '${charge.libelle} presque prête (${charge.couverturePct} %)'
        : '${charge.libelle} non couverte — reste ${Fcfa.formater(charge.montantRestant)}';

    final String detail;
    if (effort != null && joursRestants > 0) {
      detail = 'Objectif : ${Fcfa.formater(effort)} / jour requis avant le $nomEcheance.';
    } else if (joursRestants <= 0) {
      detail = 'Échéance dépassée — il reste ${Fcfa.formater(charge.montantRestant)}.';
    } else {
      detail = 'Déjà couvert — aucune action requise.';
    }

    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
            shape: BoxShape.circle, color: couleur.withValues(alpha: 0.15)),
        alignment: Alignment.center,
        child: Text(emoji, style: const TextStyle(fontSize: 14)),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titre,
              style: TextStyle(
                  color: couleur, fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(detail,
              style: const TextStyle(color: Neon.gris, fontSize: 11)),
        ]),
      ),
    ]);
  }
}

class _TuileItem extends StatelessWidget {
  const _TuileItem({
    required this.emoji,
    required this.couleur,
    required this.titre,
    required this.detail,
  });
  final String emoji;
  final Color couleur;
  final String titre;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: couleur.withValues(alpha: 0.15)),
        alignment: Alignment.center,
        child: Text(emoji, style: const TextStyle(fontSize: 14)),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titre,
              style: TextStyle(
                  color: couleur,
                  fontSize: 13,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(detail,
              style: const TextStyle(color: Neon.gris, fontSize: 11)),
        ]),
      ),
    ]);
  }
}

/// Tuile d'action : charge couverte → bouton "Payer".
class _TuileActionPaiement extends StatelessWidget {
  const _TuileActionPaiement({required this.charge, required this.onPayer});
  final CouvertureCharge charge;
  final VoidCallback onPayer;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Neon.emeraude.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Neon.emeraude.withValues(alpha: 0.35)),
      ),
      child: Row(children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Neon.emeraude.withValues(alpha: 0.15)),
          alignment: Alignment.center,
          child: const Text('🎉', style: TextStyle(fontSize: 14)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              'Objectif ${charge.libelle} atteint !',
              style: const TextStyle(
                  color: Neon.emeraude,
                  fontSize: 13,
                  fontWeight: FontWeight.w700),
            ),
            Text(
              'Vous pouvez procéder au paiement — ${Fcfa.formater(charge.montantMensuel)} disponibles.',
              style: const TextStyle(color: Neon.gris, fontSize: 11),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Neon.emeraude,
            foregroundColor: Colors.black,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            textStyle: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.w800),
          ),
          onPressed: () => _confirmerPaiement(context),
          child: const Text('Payer ✓'),
        ),
      ]),
    );
  }

  Future<void> _confirmerPaiement(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Confirmer le paiement de ${charge.libelle} ?'),
        content: Text(
          '${Fcfa.formater(charge.montantMensuel)} seront marqués comme payés pour ce mois.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Neon.emeraude,
                  foregroundColor: Colors.black),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmer')),
        ],
      ),
    );
    if (ok == true) onPayer();
  }
}

/// Tuile compact : charge déjà payée ce mois.
class _TuilePayee extends StatelessWidget {
  const _TuilePayee({required this.charge, required this.onReouvrir});
  final CouvertureCharge charge;
  final VoidCallback onReouvrir;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      const Icon(Icons.check_circle, color: Neon.emeraude, size: 14),
      const SizedBox(width: 6),
      Expanded(
        child: Text(charge.libelle,
            style:
                const TextStyle(color: Neon.gris, fontSize: 12)),
      ),
      Text(Fcfa.formater(charge.montantMensuel),
          style: const TextStyle(
              color: Neon.gris,
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()])),
      const SizedBox(width: 6),
      GestureDetector(
        onTap: onReouvrir,
        child: const Icon(Icons.undo, color: Neon.gris, size: 14),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Carte d'une charge avec barre de progression
// ---------------------------------------------------------------------------

class _CarteCharge extends ConsumerWidget {
  const _CarteCharge({
    required this.charge,
    required this.stats,
    required this.onEditer,
  });

  final CouvertureCharge charge;
  final StatsChargesFixes stats;
  final VoidCallback onEditer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fraction = charge.montantMensuel == 0
        ? 0.0
        : (charge.montantCouvert / charge.montantMensuel).clamp(0.0, 1.0);

    final Color couleur;
    if (charge.couvert) {
      couleur = Neon.emeraude;
    } else if (charge.couverturePct >= 50) {
      couleur = const Color(0xFF0891B2);
    } else if (charge.couverturePct > 0) {
      couleur = Neon.ambre;
    } else {
      couleur = Neon.crimson;
    }

    return Card(
      color: Neon.carte,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                charge.libelle,
                style: const TextStyle(color: Neon.texte, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            if (charge.couvert)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.check_circle, color: Neon.emeraude, size: 18),
              ),
            PopupMenuButton<String>(
              iconSize: 20,
              tooltip: 'Actions',
              onSelected: (v) {
                if (v == 'editer') onEditer();
                if (v == 'supprimer') _confirmerSuppression(context, ref);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'editer', child: Text('Modifier')),
                PopupMenuItem(value: 'supprimer', child: Text('Supprimer')),
              ],
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: fraction,
                    minHeight: 8,
                    backgroundColor: Neon.bordure,
                    valueColor: AlwaysStoppedAnimation<Color>(couleur),
                  ),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Text(
                    '${Fcfa.formater(charge.montantCouvert)} / ${Fcfa.formater(charge.montantMensuel)}',
                    style: const TextStyle(
                      color: Neon.gris,
                      fontSize: 11,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${charge.couverturePct} %',
                    style: TextStyle(
                      color: couleur,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ]),
              ]),
            ),
          ]),
          if (!charge.couvert) ...[
            const SizedBox(height: 6),
            Text(
              _libellePredictif(charge),
              style: TextStyle(color: couleur.withValues(alpha: 0.85), fontSize: 11),
            ),
          ],
        ]),
      ),
    );
  }

  String _libellePredictif(CouvertureCharge c) {
    final restant = c.montantRestant;
    final j = _joursAvantEcheance();
    final ech = _echeanceCharges();
    final nomEch = '5 ${_noMois[ech.month]}';
    if (restant <= 0) return 'Déjà couvert ✓';
    if (j <= 0) return 'Échéance dépassée — reste ${Fcfa.formater(restant)}.';
    final effort = (restant / j).ceil();
    return 'Reste ${Fcfa.formater(restant)} — objectif ${Fcfa.formater(effort)}/jour avant le $nomEch.';
  }

  Future<void> _confirmerSuppression(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Supprimer cette charge ?'),
        content: Text(charge.libelle),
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
          () => ref.read(actionsManagerProvider).supprimerChargeFixe(charge.id));
    }
  }
}

// ---------------------------------------------------------------------------
// Formulaire : nouvelle / modifier charge
// ---------------------------------------------------------------------------

class _FormulaireCharge extends ConsumerStatefulWidget {
  const _FormulaireCharge({this.charge});

  final CouvertureCharge? charge;

  @override
  ConsumerState<_FormulaireCharge> createState() => _FormulaireChargeState();
}

class _FormulaireChargeState extends ConsumerState<_FormulaireCharge> {
  late final _libelle = TextEditingController(text: widget.charge?.libelle ?? '');
  late final _montant = TextEditingController(
    text: widget.charge != null ? '${widget.charge!.montantMensuel}' : '',
  );
  late final _priorite = TextEditingController(
    text: widget.charge != null ? '${widget.charge!.ordrePriorite}' : '99',
  );
  bool _envoi = false;

  @override
  void dispose() {
    _libelle.dispose();
    _montant.dispose();
    _priorite.dispose();
    super.dispose();
  }

  bool get _valide =>
      _libelle.text.trim().length >= 2 &&
      (int.tryParse(_montant.text) ?? 0) > 0;

  Future<void> _enregistrer() async {
    if (!_valide) return;
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsManagerProvider).enregistrerChargeFixe(
            id: widget.charge?.id,
            libelle: _libelle.text.trim(),
            montantMensuel: int.parse(_montant.text),
            ordrePriorite: int.tryParse(_priorite.text) ?? 99,
          ),
      messageSucces: widget.charge == null ? 'Charge ajoutée.' : 'Charge mise à jour.',
    );
    if (ok && mounted) Navigator.of(context).pop();
    if (mounted) setState(() => _envoi = false);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(
            widget.charge == null ? 'Nouvelle charge fixe' : 'Modifier la charge',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ]),
        const SizedBox(height: 16),
        TextField(
          controller: _libelle,
          decoration: const InputDecoration(labelText: 'Libellé (ex: Loyer)'),
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _montant,
          decoration: const InputDecoration(
            labelText: 'Montant mensuel (FCFA)',
            suffixText: 'FCFA',
          ),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _priorite,
          decoration: const InputDecoration(
            labelText: 'Ordre de priorité',
            helperText: '1 = couvert en premier',
          ),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
          label: Text(widget.charge == null ? 'Ajouter' : 'Enregistrer'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
      ]),
    );
  }
}

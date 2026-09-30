import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/rapport_entities.dart';
import '../controllers/manager_providers.dart';

// ---------------------------------------------------------------------------
// Helpers de formatage de dates (sans dépendance à initializeDateFormatting)
// ---------------------------------------------------------------------------

const _moisLongs = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
];
const _moisCourts = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
];

String _moisAnnee(DateTime d) =>
    '${_moisLongs[d.month - 1][0].toUpperCase()}${_moisLongs[d.month - 1].substring(1)} ${d.year}';

String _ddmmyyyy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _ddmmyyyyhhmm(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _dMmc(DateTime d) => '${d.day} ${_moisCourts[d.month - 1]}';
String _dMmcAnnee(DateTime d) => '${d.day} ${_moisCourts[d.month - 1]} ${d.year}';

// ---------------------------------------------------------------------------
// Provider local : liste des fichiers sauvegardés
// ---------------------------------------------------------------------------

final _rafraichirSauvegardesProvider = StateProvider<int>((_) => 0);

final _rapportsSauvegardesProvider =
    FutureProvider.autoDispose<List<_FichierPdf>>((ref) async {
  ref.watch(_rafraichirSauvegardesProvider);
  final dir = await getApplicationDocumentsDirectory();
  final rapportsDir = Directory('${dir.path}/rapports');
  if (!rapportsDir.existsSync()) return [];
  final files = rapportsDir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.pdf'))
      .toList()
    ..sort((a, b) =>
        b.statSync().modified.compareTo(a.statSync().modified));
  return [for (final f in files) _FichierPdf(f)];
});

class _FichierPdf {
  const _FichierPdf(this.file);
  final File file;
  String get nom => file.uri.pathSegments.last;
  DateTime get modifie => file.statSync().modified;
}

// ---------------------------------------------------------------------------
// Widget principal
// ---------------------------------------------------------------------------

class VueRapport extends ConsumerWidget {
  const VueRapport({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type        = ref.watch(typeRapportProvider);
    final params      = ref.watch(rapportMensuelParamsProvider);
    final lundi       = ref.watch(semaineRapportProvider);
    final rapportAsync = ref.watch(rapportPeriodeProvider);

    return Column(
      children: [
        _BarreNavigation(type: type, params: params, lundi: lundi),
        Expanded(
          child: rapportAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => _EcranErreur(
              message: '$e',
              onRetry: () => ref.invalidate(rapportPeriodeProvider),
            ),
            data: (rapport) => _CorpsRapport(rapport: rapport, type: type),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Barre navigation (toggle + navigation période)
// ---------------------------------------------------------------------------

class _BarreNavigation extends ConsumerWidget {
  const _BarreNavigation({
    required this.type,
    required this.params,
    required this.lundi,
  });

  final TypeRapport type;
  final (int, int) params;
  final DateTime lundi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        children: [
          SegmentedButton<TypeRapport>(
            selected: {type},
            segments: const [
              ButtonSegment(
                value: TypeRapport.semaine,
                label: Text('Semaine'),
                icon: Icon(Icons.view_week_outlined),
              ),
              ButtonSegment(
                value: TypeRapport.mois,
                label: Text('Mois'),
                icon: Icon(Icons.calendar_month_outlined),
              ),
            ],
            onSelectionChanged: (s) =>
                ref.read(typeRapportProvider.notifier).state = s.first,
          ),
          const SizedBox(height: 6),
          _Navigateur(type: type, params: params, lundi: lundi),
        ],
      ),
    );
  }
}

class _Navigateur extends ConsumerWidget {
  const _Navigateur({
    required this.type,
    required this.params,
    required this.lundi,
  });

  final TypeRapport type;
  final (int, int) params;
  final DateTime lundi;

  String get _label {
    if (type == TypeRapport.mois) {
      final (annee, mois) = params;
      return _moisAnnee(DateTime(annee, mois));
    }
    final fin = lundi.add(const Duration(days: 6));
    return '${_dMmc(lundi)} — ${_dMmcAnnee(fin)}';
  }

  bool get _peutAvancer {
    final now = DateTime.now();
    if (type == TypeRapport.mois) {
      final (annee, mois) = params;
      return DateTime(annee, mois + 1).isBefore(now);
    }
    return lundi.add(const Duration(days: 7)).isBefore(now);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => _reculer(ref),
        ),
        Expanded(
          child: Text(
            _label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          onPressed: _peutAvancer ? () => _avancer(ref) : null,
        ),
      ],
    );
  }

  void _reculer(WidgetRef ref) {
    if (type == TypeRapport.mois) {
      final (a, m) = params;
      final d = DateTime(a, m - 1);
      ref.read(rapportMensuelParamsProvider.notifier).state = (d.year, d.month);
    } else {
      ref.read(semaineRapportProvider.notifier).state =
          lundi.subtract(const Duration(days: 7));
    }
  }

  void _avancer(WidgetRef ref) {
    if (type == TypeRapport.mois) {
      final (a, m) = params;
      final d = DateTime(a, m + 1);
      ref.read(rapportMensuelParamsProvider.notifier).state = (d.year, d.month);
    } else {
      ref.read(semaineRapportProvider.notifier).state =
          lundi.add(const Duration(days: 7));
    }
  }
}

// ---------------------------------------------------------------------------
// Corps du rapport
// ---------------------------------------------------------------------------

class _CorpsRapport extends StatelessWidget {
  const _CorpsRapport({required this.rapport, required this.type});

  final RapportPeriode rapport;
  final TypeRapport type;

  @override
  Widget build(BuildContext context) {
    final soldeColor = rapport.solde >= 0 ? Neon.emeraude : Neon.crimson;
    final bnColor    = rapport.beneficeNet >= 0 ? Neon.emeraude : Neon.crimson;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // ── CA ────────────────────────────────────────────────────────────
        _SectionCard(
          titre: 'Chiffre d\'affaires',
          icone: Icons.storefront_outlined,
          couleur: Neon.cyan,
          enfants: [
            _Ligne('CA total', Fcfa.formater(rapport.ca), gras: true),
            _Ligne('Nb. commandes', '${rapport.nbCommandes}'),
          ],
        ),
        const SizedBox(height: 12),

        // ── Achats ────────────────────────────────────────────────────────
        _SectionCard(
          titre: 'Achats fournisseurs',
          icone: Icons.shopping_cart_outlined,
          couleur: Neon.ambre,
          enfants: [
            for (final a in rapport.achatParCategorie)
              _Ligne('${a.emoji} ${a.nom}', Fcfa.formater(a.montant)),
            if (rapport.achatParCategorie.isEmpty)
              const _Ligne('Aucun achat cette période', '—'),
            _Ligne('Total achats', Fcfa.formater(rapport.achatsTotal), gras: true),
          ],
        ),
        const SizedBox(height: 12),

        // ── Charges fixes (mensuel seulement) ────────────────────────────
        if (type == TypeRapport.mois) ...[
          _SectionCard(
            titre: 'Charges fixes',
            icone: Icons.receipt_long_outlined,
            couleur: const Color(0xFF8B5CF6),
            enfants: [
              for (final c in rapport.chargesDetail)
                _Ligne(c.libelle, Fcfa.formater(c.montant)),
              if (rapport.chargesDetail.isEmpty)
                const _Ligne('Aucune charge configurée', '—'),
              _Ligne('Total charges', Fcfa.formater(rapport.chargesFixes), gras: true),
            ],
          ),
          const SizedBox(height: 12),
        ],

        // ── Résultat ─────────────────────────────────────────────────────
        _SectionCard(
          titre: 'Résultat',
          icone: Icons.balance_outlined,
          couleur: soldeColor,
          enfants: [
            _Ligne(
              'Solde (CA − Achats)',
              Fcfa.formater(rapport.solde),
              couleur: soldeColor,
              gras: type == TypeRapport.semaine,
            ),
            if (type == TypeRapport.mois)
              _Ligne(
                'Bénéfice net (après charges)',
                Fcfa.formater(rapport.beneficeNet),
                gras: true,
                couleur: bnColor,
              ),
          ],
        ),
        const SizedBox(height: 24),

        // ── Actions ───────────────────────────────────────────────────────
        _BoutonsActions(rapport: rapport, type: type),
        const SizedBox(height: 28),

        // ── Rapports sauvegardés ──────────────────────────────────────────
        const _SectionSauvegardes(),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Boutons Télécharger / Partager
// ---------------------------------------------------------------------------

class _BoutonsActions extends ConsumerStatefulWidget {
  const _BoutonsActions({required this.rapport, required this.type});

  final RapportPeriode rapport;
  final TypeRapport type;

  @override
  ConsumerState<_BoutonsActions> createState() => _BoutonsActionsState();
}

class _BoutonsActionsState extends ConsumerState<_BoutonsActions> {
  bool _telecharging = false;
  bool _partageant   = false;

  String _nomFichier() {
    final r = widget.rapport;
    if (widget.type == TypeRapport.mois) {
      final label = '${r.debut.year}-${r.debut.month.toString().padLeft(2, '0')}';
      return 'BIK_Resto_mensuel_$label.pdf';
    }
    final semaine = _numSemaine(r.debut);
    final annee   = r.debut.year;
    return 'BIK_Resto_semaine_${annee}_S${semaine.toString().padLeft(2, '0')}.pdf';
  }

  int _numSemaine(DateTime d) {
    final premierJanvier = DateTime(d.year, 1, 1);
    final jourAnnee = d.difference(premierJanvier).inDays;
    return ((jourAnnee + premierJanvier.weekday - 1) ~/ 7) + 1;
  }

  Future<Uint8List> _generer() =>
      _genererPdf(widget.rapport, widget.type);

  Future<void> _telecharger() async {
    setState(() => _telecharging = true);
    try {
      final bytes = await _generer();
      final nom   = _nomFichier();

      final docDir     = await getApplicationDocumentsDirectory();
      final rapportsDir = Directory('${docDir.path}/rapports');
      if (!rapportsDir.existsSync()) rapportsDir.createSync(recursive: true);
      final file = File('${rapportsDir.path}/$nom');
      await file.writeAsBytes(bytes);

      if (!mounted) return;
      ref.read(_rafraichirSauvegardesProvider.notifier).state++;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Sauvegardé : $nom'),
        backgroundColor: Neon.emeraude,
        action: SnackBarAction(
          label: 'Partager',
          textColor: Neon.texte,
          onPressed: () => Printing.sharePdf(bytes: bytes, filename: nom),
        ),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Erreur : $e'),
        backgroundColor: Neon.crimson,
      ));
    } finally {
      if (mounted) setState(() => _telecharging = false);
    }
  }

  Future<void> _partager() async {
    setState(() => _partageant = true);
    try {
      final bytes = await _generer();
      await Printing.sharePdf(bytes: bytes, filename: _nomFichier());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Erreur PDF : $e'),
        backgroundColor: Neon.crimson,
      ));
    } finally {
      if (mounted) setState(() => _partageant = false);
    }
  }

  Widget _spinner() => const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Neon.emeraude),
            icon: _telecharging ? _spinner() : const Icon(Icons.download_outlined),
            label: const Text('Télécharger'),
            onPressed: (_telecharging || _partageant) ? null : _telecharger,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            icon: _partageant ? _spinner() : const Icon(Icons.share_outlined),
            label: const Text('Partager'),
            onPressed: (_telecharging || _partageant) ? null : _partager,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Section : rapports sauvegardés
// ---------------------------------------------------------------------------

class _SectionSauvegardes extends ConsumerWidget {
  const _SectionSauvegardes();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_rapportsSauvegardesProvider);
    return async.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (liste) {
        if (liste.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.folder_outlined, size: 15, color: Neon.gris),
              const SizedBox(width: 6),
              const Text(
                'RAPPORTS SAUVEGARDÉS',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: Neon.gris,
                ),
              ),
              const Spacer(),
              Text(
                '${liste.length} fichier${liste.length > 1 ? 's' : ''}',
                style: const TextStyle(fontSize: 10, color: Neon.gris),
              ),
            ]),
            const SizedBox(height: 10),
            for (final f in liste) _CarteFichier(fichier: f),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }
}

class _CarteFichier extends ConsumerWidget {
  const _CarteFichier({required this.fichier});
  final _FichierPdf fichier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Neon.bordure),
      ),
      child: Row(children: [
        const Icon(Icons.picture_as_pdf_outlined, size: 22, color: Neon.ambre),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fichier.nom,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                _ddmmyyyyhhmm(fichier.modifie),
                style: const TextStyle(fontSize: 10, color: Neon.gris),
              ),
            ],
          ),
        ),
        // Partager
        IconButton(
          icon: const Icon(Icons.share_outlined, size: 18),
          tooltip: 'Partager',
          onPressed: () async {
            final bytes = await fichier.file.readAsBytes();
            await Printing.sharePdf(bytes: bytes, filename: fichier.nom);
          },
        ),
        // Supprimer
        IconButton(
          icon: const Icon(Icons.delete_outline, size: 18, color: Neon.crimson),
          tooltip: 'Supprimer',
          onPressed: () => _confirmerSuppression(context, ref),
        ),
      ]),
    );
  }

  Future<void> _confirmerSuppression(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Supprimer ?'),
        content: Text(fichier.nom),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Neon.crimson),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await fichier.file.delete();
      ref.read(_rafraichirSauvegardesProvider.notifier).state++;
    }
  }
}

// ---------------------------------------------------------------------------
// Erreur
// ---------------------------------------------------------------------------

class _EcranErreur extends StatelessWidget {
  const _EcranErreur({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Neon.crimson, size: 48),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Neon.crimson, fontSize: 13),
            ),
            const SizedBox(height: 8),
            const Text(
              'Vérifiez que les migrations SQL ont été appliquées\n'
              'dans votre projet Supabase.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Neon.gris, fontSize: 11),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text('Réessayer'),
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Composants UI communs
// ---------------------------------------------------------------------------

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.titre,
    required this.icone,
    required this.couleur,
    required this.enfants,
  });

  final String titre;
  final IconData icone;
  final Color couleur;
  final List<Widget> enfants;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: couleur, width: 3)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icone, size: 18, color: couleur),
            const SizedBox(width: 8),
            Text(titre,
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: couleur)),
          ]),
          const SizedBox(height: 12),
          ...enfants,
        ],
      ),
    );
  }
}

class _Ligne extends StatelessWidget {
  const _Ligne(this.label, this.valeur, {this.gras = false, this.couleur});

  final String label;
  final String valeur;
  final bool gras;
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Neon.gris, fontSize: 13),
            ),
          ),
          Text(
            valeur,
            style: TextStyle(
              fontWeight: gras ? FontWeight.bold : FontWeight.normal,
              color: couleur,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Génération PDF
// ---------------------------------------------------------------------------

Future<Uint8List> _genererPdf(RapportPeriode r, TypeRapport type) async {
  final doc = pw.Document();
  final now  = _ddmmyyyyhhmm(DateTime.now());

  final String periodeLabel;
  final String typePdf;
  if (type == TypeRapport.mois) {
    periodeLabel = _moisAnnee(r.debut);
    typePdf = 'Rapport mensuel';
  } else {
    periodeLabel = 'Semaine du ${_ddmmyyyy(r.debut)} au ${_ddmmyyyy(r.fin)}';
    typePdf = 'Rapport hebdomadaire';
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      header: (_) => _pdfHeader(r.restaurantNom, typePdf, periodeLabel),
      footer: (_) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Généré le $now — BIK Resto',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
        ),
      ),
      build: (_) => [
        pw.SizedBox(height: 20),
        _pdfSection('Chiffre d\'affaires', [
          _pdfLigne('CA total', Fcfa.formater(r.ca), gras: true),
          _pdfLigne('Nb. commandes', '${r.nbCommandes}'),
        ]),
        pw.SizedBox(height: 14),
        _pdfSection('Achats fournisseurs', [
          for (final a in r.achatParCategorie)
            _pdfLigne('${a.emoji} ${a.nom}', Fcfa.formater(a.montant)),
          if (r.achatParCategorie.isEmpty)
            _pdfLigne('Aucun achat cette période', '—'),
          _pdfLigne('Total achats', Fcfa.formater(r.achatsTotal), gras: true),
        ]),
        if (type == TypeRapport.mois) ...[
          pw.SizedBox(height: 14),
          _pdfSection('Charges fixes', [
            for (final c in r.chargesDetail)
              _pdfLigne(c.libelle, Fcfa.formater(c.montant)),
            if (r.chargesDetail.isEmpty) _pdfLigne('Aucune charge configurée', '—'),
            _pdfLigne('Total charges', Fcfa.formater(r.chargesFixes), gras: true),
          ]),
        ],
        pw.SizedBox(height: 14),
        _pdfSection('Résultat', [
          _pdfLigne(
            'Solde (CA − Achats)',
            Fcfa.formater(r.solde),
            couleur: r.solde >= 0 ? PdfColors.green800 : PdfColors.red700,
            gras: type == TypeRapport.semaine,
          ),
          if (type == TypeRapport.mois)
            _pdfLigne(
              'Bénéfice net (après charges)',
              Fcfa.formater(r.beneficeNet),
              gras: true,
              couleur:
                  r.beneficeNet >= 0 ? PdfColors.green800 : PdfColors.red700,
            ),
        ]),
      ],
    ),
  );

  return Uint8List.fromList(await doc.save());
}

pw.Widget _pdfHeader(String nom, String type, String periode) =>
    pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text('BIK Resto — $type',
          style: const pw.TextStyle(
              fontSize: 20,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey800)),
      pw.SizedBox(height: 4),
      pw.Text('$nom  ·  $periode',
          style: const pw.TextStyle(fontSize: 13, color: PdfColors.blueGrey600)),
      pw.Divider(color: PdfColors.blueGrey200),
    ]);

pw.Widget _pdfSection(String titre, List<pw.Widget> lignes) => pw.Container(
      decoration: const pw.BoxDecoration(
        border: pw.Border(
            left: pw.BorderSide(color: PdfColors.blueGrey300, width: 3)),
      ),
      padding: const pw.EdgeInsets.fromLTRB(12, 6, 6, 6),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(titre,
            style: const pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blueGrey700)),
        pw.SizedBox(height: 6),
        ...lignes,
      ]),
    );

pw.Widget _pdfLigne(
  String label,
  String valeur, {
  bool gras = false,
  PdfColor? couleur,
}) =>
    pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label,
              style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight:
                      gras ? pw.FontWeight.bold : pw.FontWeight.normal)),
          pw.Text(valeur,
              style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight:
                      gras ? pw.FontWeight.bold : pw.FontWeight.normal,
                  color: couleur)),
        ],
      ),
    );

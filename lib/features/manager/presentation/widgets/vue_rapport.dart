import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/rapport_entities.dart';
import '../controllers/manager_providers.dart';

const _emailComptable = 'capitalesupermarche@gmail.com';

/// Écran « Rapport mensuel » — génère un PDF et permet de le partager.
class VueRapport extends ConsumerWidget {
  const VueRapport({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final params = ref.watch(rapportMensuelParamsProvider);
    final (annee, mois) = params;
    final rapportAsync = ref.watch(rapportMensuelProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Selecteur(annee: annee, mois: mois),
        Expanded(
          child: rapportAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: Text('Erreur : $e',
                  style: const TextStyle(color: Neon.crimson)),
            ),
            data: (rapport) => _CorpsRapport(rapport: rapport),
          ),
        ),
      ],
    );
  }
}

// ── Sélecteur mois/année ──────────────────────────────────────────────────────

class _Selecteur extends ConsumerWidget {
  const _Selecteur({required this.annee, required this.mois});

  final int annee;
  final int mois;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = DateFormat('MMMM yyyy', 'fr_FR').format(DateTime(annee, mois));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: 'Mois précédent',
            onPressed: () => _changer(ref, -1),
          ),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Mois suivant',
            onPressed: DateTime(annee, mois + 1).isAfter(DateTime.now())
                ? null
                : () => _changer(ref, 1),
          ),
        ],
      ),
    );
  }

  void _changer(WidgetRef ref, int delta) {
    final date = DateTime(annee, mois + delta);
    ref.read(rapportMensuelParamsProvider.notifier).state =
        (date.year, date.month);
  }
}

// ── Corps du rapport ──────────────────────────────────────────────────────────

class _CorpsRapport extends StatelessWidget {
  const _CorpsRapport({required this.rapport});

  final RapportMensuel rapport;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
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
        _SectionCard(
          titre: 'Achats fournisseurs',
          icone: Icons.shopping_cart_outlined,
          couleur: Neon.ambre,
          enfants: [
            for (final a in rapport.achatParCategorie)
              _Ligne('${a.emoji} ${a.nom}', Fcfa.formater(a.montant)),
            if (rapport.achatParCategorie.isEmpty)
              const _Ligne('(aucun achat ce mois)', '—'),
            _Ligne('Total achats', Fcfa.formater(rapport.achatsTotal),
                gras: true),
          ],
        ),
        const SizedBox(height: 12),
        _SectionCard(
          titre: 'Charges fixes',
          icone: Icons.receipt_long_outlined,
          couleur: const Color(0xFF8B5CF6),
          enfants: [
            for (final c in rapport.chargesDetail)
              _Ligne(c.libelle, Fcfa.formater(c.montant)),
            _Ligne('Total charges', Fcfa.formater(rapport.chargesFixes),
                gras: true),
          ],
        ),
        const SizedBox(height: 12),
        _SectionCard(
          titre: 'Résultat',
          icone: Icons.balance_outlined,
          couleur: rapport.beneficeNet >= 0 ? Neon.emeraude : Neon.crimson,
          enfants: [
            _Ligne(
              'Solde (CA − Achats)',
              Fcfa.formater(rapport.solde),
              couleur: rapport.solde >= 0 ? Neon.emeraude : Neon.crimson,
            ),
            _Ligne(
              'Bénéfice net (après charges)',
              Fcfa.formater(rapport.beneficeNet),
              gras: true,
              couleur: rapport.beneficeNet >= 0 ? Neon.emeraude : Neon.crimson,
            ),
          ],
        ),
        const SizedBox(height: 24),
        _BoutonsActions(rapport: rapport),
        const SizedBox(height: 16),
      ],
    );
  }
}

// ── Boutons Partager PDF / Envoyer par email ──────────────────────────────────

class _BoutonsActions extends StatelessWidget {
  const _BoutonsActions({required this.rapport});

  final RapportMensuel rapport;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Partager PDF'),
            onPressed: () => _partagerPdf(context, rapport),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.email_outlined),
            label: const Text('Envoyer email'),
            onPressed: () => _envoyerEmail(rapport),
          ),
        ),
      ],
    );
  }

  Future<void> _partagerPdf(BuildContext context, RapportMensuel r) async {
    try {
      final bytes = await _genererPdf(r);
      final nomMois = DateFormat('yyyy-MM', 'fr_FR').format(DateTime(r.annee, r.mois));
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'rapport_${r.restaurantNom}_$nomMois.pdf',
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur PDF : $e'),
              backgroundColor: Neon.crimson),
        );
      }
    }
  }

  Future<void> _envoyerEmail(RapportMensuel r) async {
    final moisLabel = DateFormat('MMMM yyyy', 'fr_FR').format(DateTime(r.annee, r.mois));
    final sujet = Uri.encodeComponent(
        'Rapport mensuel ${r.restaurantNom} — $moisLabel');
    final corps = Uri.encodeComponent(_corpsEmail(r, moisLabel));
    final uri = Uri.parse('mailto:$_emailComptable?subject=$sujet&body=$corps');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  String _corpsEmail(RapportMensuel r, String moisLabel) {
    final sb = StringBuffer();
    sb.writeln('Rapport mensuel — ${r.restaurantNom}');
    sb.writeln('Période : $moisLabel');
    sb.writeln();
    sb.writeln('CHIFFRE D\'AFFAIRES');
    sb.writeln('CA total : ${Fcfa.formater(r.ca)}');
    sb.writeln('Nb. commandes : ${r.nbCommandes}');
    sb.writeln();
    sb.writeln('ACHATS FOURNISSEURS');
    for (final a in r.achatParCategorie) {
      sb.writeln('${a.emoji} ${a.nom} : ${Fcfa.formater(a.montant)}');
    }
    sb.writeln('Total achats : ${Fcfa.formater(r.achatsTotal)}');
    sb.writeln();
    sb.writeln('CHARGES FIXES');
    for (final c in r.chargesDetail) {
      sb.writeln('${c.libelle} : ${Fcfa.formater(c.montant)}');
    }
    sb.writeln('Total charges : ${Fcfa.formater(r.chargesFixes)}');
    sb.writeln();
    sb.writeln('RÉSULTAT');
    sb.writeln('Solde (CA - Achats) : ${Fcfa.formater(r.solde)}');
    sb.writeln('Bénéfice net : ${Fcfa.formater(r.beneficeNet)}');
    sb.writeln();
    sb.writeln('---');
    sb.writeln('Généré par BIK Resto le ${DateFormat('dd/MM/yyyy').format(DateTime.now())}');
    return sb.toString();
  }
}

// ── Génération PDF (package pdf) ─────────────────────────────────────────────

Future<Uint8List> _genererPdf(RapportMensuel r) async {
  final doc = pw.Document();
  final moisLabel =
      DateFormat('MMMM yyyy', 'fr_FR').format(DateTime(r.annee, r.mois));
  final dateGen = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      header: (_) => _pdfHeader(r.restaurantNom, moisLabel),
      footer: (_) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Généré le $dateGen — BIK Resto',
          // ignore: prefer_const_constructors
          style: pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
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
            _pdfLigne('(aucun achat ce mois)', '—'),
          _pdfLigne('Total achats', Fcfa.formater(r.achatsTotal), gras: true),
        ]),
        pw.SizedBox(height: 14),
        _pdfSection('Charges fixes', [
          for (final c in r.chargesDetail)
            _pdfLigne(c.libelle, Fcfa.formater(c.montant)),
          _pdfLigne('Total charges', Fcfa.formater(r.chargesFixes), gras: true),
        ]),
        pw.SizedBox(height: 14),
        _pdfSection('Résultat', [
          _pdfLigne('Solde (CA − Achats)', Fcfa.formater(r.solde),
              couleur: r.solde >= 0 ? PdfColors.green800 : PdfColors.red700),
          _pdfLigne('Bénéfice net (après charges)',
              Fcfa.formater(r.beneficeNet),
              gras: true,
              couleur: r.beneficeNet >= 0
                  ? PdfColors.green800
                  : PdfColors.red700),
        ]),
      ],
    ),
  );

  return Uint8List.fromList(await doc.save());
}

pw.Widget _pdfHeader(String nom, String periode) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text('BIK Resto — Rapport mensuel',
            style: const pw.TextStyle(
                fontSize: 20,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blueGrey800)),
        pw.SizedBox(height: 4),
        pw.Text('$nom  ·  $periode',
            style: const pw.TextStyle(fontSize: 13, color: PdfColors.blueGrey600)),
        pw.Divider(color: PdfColors.blueGrey200),
      ],
    );

pw.Widget _pdfSection(String titre, List<pw.Widget> lignes) => pw.Container(
      decoration: const pw.BoxDecoration(
        border: pw.Border(
            left: pw.BorderSide(color: PdfColors.blueGrey300, width: 3)),
      ),
      padding: const pw.EdgeInsets.fromLTRB(12, 6, 6, 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(titre,
              style: const pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.blueGrey700)),
          pw.SizedBox(height: 6),
          ...lignes,
        ],
      ),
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
                  fontWeight: gras ? pw.FontWeight.bold : pw.FontWeight.normal)),
          pw.Text(valeur,
              style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: gras ? pw.FontWeight.bold : pw.FontWeight.normal,
                  color: couleur)),
        ],
      ),
    );

// ── Composants UI communs ─────────────────────────────────────────────────────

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
    final style = TextStyle(
      fontWeight: gras ? FontWeight.bold : FontWeight.normal,
      color: couleur,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: style.copyWith(color: Neon.gris))),
          Text(valeur, style: style),
        ],
      ),
    );
  }
}

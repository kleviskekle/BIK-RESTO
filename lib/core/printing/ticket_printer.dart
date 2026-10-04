import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../features/serveuse/domain/entities/panier.dart';
import '../../features/serveuse/domain/entities/produit.dart';
import '../utils/fcfa.dart' show Fcfa;

// Largeurs papier thermique
const _format58 = PdfPageFormat(58 * PdfPageFormat.mm, double.infinity, marginAll: 3 * PdfPageFormat.mm);
const _format80 = PdfPageFormat(80 * PdfPageFormat.mm, double.infinity, marginAll: 4 * PdfPageFormat.mm);

/// Service d'impression thermique : routage par destination + templates de tickets.
abstract final class TicketPrinter {
  // ── Routage ────────────────────────────────────────────────────────────────

  /// Sépare les lignes du panier par destination imprimante.
  static Map<PrinterTarget, List<LignePanier>> splitParDestination(Panier panier) => {
        PrinterTarget.kitchen: [
          for (final l in panier.lignes)
            if (l.produit.printerTarget == PrinterTarget.kitchen && !l.produit.sansPreparation) l,
        ],
        PrinterTarget.bar: [
          for (final l in panier.lignes)
            if (l.produit.printerTarget == PrinterTarget.bar) l,
        ],
        PrinterTarget.caisse: panier.lignes,
      };

  // ── Ticket Cuisine / Bar (gros caractères, sans prix) ─────────────────────

  static Future<void> imprimerTicketPreparation({
    required String nomEtablissement,
    required String numeroCommande,
    required List<LignePanier> lignes,
    required String destination, // 'CUISINE' ou 'BAR'
    String? table,
    String? nomEmploye,
    required DateTime maintenant,
  }) async {
    if (lignes.isEmpty) return;
    final pdf = pw.Document();
    pdf.addPage(pw.Page(
      pageFormat: _format80,
      orientation: pw.PageOrientation.portrait,
      build: (_) => _cuisinieTicket(
        etablissement: nomEtablissement,
        numero: numeroCommande,
        lignes: lignes,
        destination: destination,
        table: table,
        employe: nomEmploye,
        date: maintenant,
      ),
    ));
    await _imprimer(pdf);
  }

  // ── Ticket Caisse (détail complet + total + mode paiement) ────────────────

  static Future<void> imprimerTicketCaisse({
    required String nomEtablissement,
    required String numeroCommande,
    required List<LignePanier> lignes,
    required int total,
    required String modePaiement,
    required DateTime maintenant,
  }) async {
    if (lignes.isEmpty) return;
    final pdf = pw.Document();
    pdf.addPage(pw.Page(
      pageFormat: _format58,
      orientation: pw.PageOrientation.portrait,
      build: (_) => _caisseTicket(
        etablissement: nomEtablissement,
        numero: numeroCommande,
        lignes: lignes,
        total: total,
        modePaiement: modePaiement,
        date: maintenant,
      ),
    ));
    await _imprimer(pdf);
  }

  // ── Ticket Caisse depuis une CommandeManager (pour l'impression auto) ─────

  static Future<void> imprimerTicketCaisseManager({
    Printer? imprimante,
    required String nomEtablissement,
    required String numeroCommande,
    required List<({String produit, int quantite, int prixUnitaire})> lignes,
    required int total,
    required String modePaiement,
    required DateTime date,
  }) async {
    if (lignes.isEmpty) return;
    final pdf = pw.Document();
    pdf.addPage(pw.Page(
      pageFormat: _format58,
      orientation: pw.PageOrientation.portrait,
      build: (_) => _caisseTicketManager(
        etablissement: nomEtablissement,
        numero: numeroCommande,
        lignes: lignes,
        total: total,
        modePaiement: modePaiement,
        date: date,
      ),
    ));
    await _imprimer(pdf, imprimante: imprimante);
  }

  // ── Bon de préparation Manager (articles groupés par poste) ───────────────

  /// Imprime un ticket de préparation cuisine/grill/bar depuis les données
  /// [LigneManager] (pas de prix — gros caractères pour la cuisine).
  static Future<void> imprimerBonPreparationManager({
    Printer? imprimante,
    required String nomEtablissement,
    required String numeroCommande,
    required List<({String produit, int quantite})> lignes,
    required String destination,
    String? table,
    String? nomEmploye,
    required DateTime maintenant,
  }) async {
    if (lignes.isEmpty) return;
    final pdf = pw.Document();
    pdf.addPage(pw.Page(
      pageFormat: _format80,
      orientation: pw.PageOrientation.portrait,
      build: (_) => _cuisinieTicketManager(
        etablissement: nomEtablissement,
        numero: numeroCommande,
        lignes: lignes,
        destination: destination,
        table: table,
        employe: nomEmploye,
        date: maintenant,
      ),
    ));
    await _imprimer(pdf, imprimante: imprimante);
  }

  // ── Routine d'impression (directe ou dialogue) ────────────────────────────

  /// Envoie [pdf] à [imprimante] en mode silencieux si disponible,
  /// ou ouvre le dialogue système en fallback.
  static Future<void> _imprimer(pw.Document pdf, {Printer? imprimante}) async {
    final bytes = await pdf.save();
    if (imprimante != null) {
      try {
        await Printing.directPrintPdf(
          printer: imprimante,
          onLayout: (_) async => bytes,
          name: 'Ticket BIK',
        );
        return;
      } catch (e) {
        debugPrint('TicketPrinter.directPrint échoué ($e) — fallback dialogue');
        rethrow;
      }
    }
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  // ── Imprime tous les tickets d'une commande (caisse + prépa) ──────────────

  static Future<void> imprimerTout({
    required String nomEtablissement,
    required String numeroCommande,
    required Panier panier,
    required String modePaiement,
    String? table,
    String? nomEmploye,
    required DateTime maintenant,
  }) async {
    final par = splitParDestination(panier);

    await imprimerTicketCaisse(
      nomEtablissement: nomEtablissement,
      numeroCommande: numeroCommande,
      lignes: panier.lignes,
      total: panier.total,
      modePaiement: modePaiement,
      maintenant: maintenant,
    );

    final kitchen = par[PrinterTarget.kitchen] ?? [];
    if (kitchen.isNotEmpty) {
      await imprimerTicketPreparation(
        nomEtablissement: nomEtablissement,
        numeroCommande: numeroCommande,
        lignes: kitchen,
        destination: 'CUISINE',
        table: table,
        nomEmploye: nomEmploye,
        maintenant: maintenant,
      );
    }

    final bar = par[PrinterTarget.bar] ?? [];
    if (bar.isNotEmpty) {
      await imprimerTicketPreparation(
        nomEtablissement: nomEtablissement,
        numeroCommande: numeroCommande,
        lignes: bar,
        destination: 'BAR',
        table: table,
        nomEmploye: nomEmploye,
        maintenant: maintenant,
      );
    }
  }

  // ── Template : bon de préparation depuis données Manager ─────────────────

  static pw.Widget _cuisinieTicketManager({
    required String etablissement,
    required String numero,
    required List<({String produit, int quantite})> lignes,
    required String destination,
    String? table,
    String? employe,
    required DateTime date,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Center(
          child: pw.Text(
            destination,
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Center(
          child: pw.Text(
            '--- #$numero ---',
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
        ),
        pw.SizedBox(height: 4),
        if (table != null && table.isNotEmpty)
          pw.Center(child: pw.Text('Table $table', style: pw.TextStyle(fontSize: 14))),
        if (employe != null)
          pw.Center(child: pw.Text(employe, style: const pw.TextStyle(fontSize: 11))),
        pw.Center(
          child: pw.Text('${_ddmmyyyy(date)} ${_hhmm(date)}',
              style: const pw.TextStyle(fontSize: 10)),
        ),
        pw.SizedBox(height: 8),
        pw.Divider(thickness: 1),
        for (final l in lignes)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 3),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(l.produit,
                      style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                ),
                pw.Text(
                  'x${l.quantite}',
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
        pw.Divider(thickness: 1),
        pw.SizedBox(height: 4),
        pw.Center(child: pw.Text(etablissement, style: const pw.TextStyle(fontSize: 9))),
      ],
    );
  }

  // ── Helpers formatage ──────────────────────────────────────────────────────

  static String _hhmm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static String _ddmmyyyy(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  static String _libelleMode(String mode) => switch (mode) {
        'espece' => 'Espèces',
        'carte' => 'Carte bancaire',
        'mobile_money' => 'Mobile Money',
        'en_attente' => 'À encaisser',
        _ => mode,
      };

  // ── Templates PDF ──────────────────────────────────────────────────────────

  static pw.Widget _cuisinieTicket({
    required String etablissement,
    required String numero,
    required List<LignePanier> lignes,
    required String destination,
    String? table,
    String? employe,
    required DateTime date,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        // En-tête destination
        pw.Center(
          child: pw.Text(
            destination,
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Center(
          child: pw.Text(
            '--- #$numero ---',
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
        ),
        pw.SizedBox(height: 4),
        if (table != null && table.isNotEmpty)
          pw.Center(child: pw.Text('Table $table', style: pw.TextStyle(fontSize: 14))),
        if (employe != null)
          pw.Center(child: pw.Text(employe, style: const pw.TextStyle(fontSize: 11))),
        pw.Center(
          child: pw.Text('${_ddmmyyyy(date)} ${_hhmm(date)}',
              style: const pw.TextStyle(fontSize: 10)),
        ),
        pw.SizedBox(height: 8),
        pw.Divider(thickness: 1),
        // Articles (gros caractères, sans prix)
        for (final l in lignes)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 3),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(l.produit.nom,
                      style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                ),
                pw.Text(
                  'x${l.quantite}',
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
        pw.Divider(thickness: 1),
        pw.SizedBox(height: 4),
        pw.Center(child: pw.Text(etablissement, style: const pw.TextStyle(fontSize: 9))),
      ],
    );
  }

  static pw.Widget _caisseTicket({
    required String etablissement,
    required String numero,
    required List<LignePanier> lignes,
    required int total,
    required String modePaiement,
    required DateTime date,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        // ── En-tête ──────────────────────────────────────────────────────────
        pw.Text(
          'LA CAPITALE',
          style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          textAlign: pw.TextAlign.center,
        ),
        pw.SizedBox(height: 2),
        pw.Text('+228 97 39 58 16 / 97 28 14 14',
            style: const pw.TextStyle(fontSize: 9), textAlign: pw.TextAlign.center),
        pw.Text('Caisse N°1 : Gérant',
            style: const pw.TextStyle(fontSize: 9), textAlign: pw.TextAlign.center),
        pw.Divider(thickness: 0.5),
        // ── Infos commande (2 colonnes) ───────────────────────────────────────
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Billet N° : $numero', style: const pw.TextStyle(fontSize: 9)),
            pw.Text(_ddmmyyyy(date), style: const pw.TextStyle(fontSize: 9)),
          ],
        ),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('', style: const pw.TextStyle(fontSize: 9)),
            pw.Text(_hhmm(date), style: const pw.TextStyle(fontSize: 9)),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Divider(thickness: 0.5),
        // ── En-tête tableau ───────────────────────────────────────────────────
        pw.Row(
          children: [
            pw.Expanded(
                flex: 5,
                child: pw.Text('Article',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))),
            pw.Container(
                width: 18,
                child: pw.Text('Qté',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                    textAlign: pw.TextAlign.center)),
            pw.Expanded(
                flex: 3,
                child: pw.Text('P.U.',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                    textAlign: pw.TextAlign.right)),
            pw.Expanded(
                flex: 3,
                child: pw.Text('Total',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                    textAlign: pw.TextAlign.right)),
          ],
        ),
        pw.Divider(thickness: 0.5),
        // ── Lignes articles ───────────────────────────────────────────────────
        for (final l in lignes)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 1),
            child: pw.Row(
              children: [
                pw.Expanded(
                    flex: 5,
                    child: pw.Text(l.produit.nom, style: const pw.TextStyle(fontSize: 9))),
                pw.Container(
                    width: 18,
                    child: pw.Text('${l.quantite}',
                        style: const pw.TextStyle(fontSize: 9),
                        textAlign: pw.TextAlign.center)),
                pw.Expanded(
                    flex: 3,
                    child: pw.Text(_fmt(l.produit.prix),
                        style: const pw.TextStyle(fontSize: 9),
                        textAlign: pw.TextAlign.right)),
                pw.Expanded(
                    flex: 3,
                    child: pw.Text(_fmt(l.sousTotal),
                        style: const pw.TextStyle(fontSize: 9),
                        textAlign: pw.TextAlign.right)),
              ],
            ),
          ),
        pw.Divider(thickness: 0.5),
        pw.SizedBox(height: 4),
        // ── Total & paiement ──────────────────────────────────────────────────
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('TOTAL',
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.Text(_fmt(total),
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          ],
        ),
        pw.SizedBox(height: 2),
        pw.Text(_libelleMode(modePaiement), style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 10),
        // ── QR Code ───────────────────────────────────────────────────────────
        pw.BarcodeWidget(
          barcode: pw.Barcode.qrCode(),
          data: numero,
          width: 72,
          height: 72,
        ),
        pw.SizedBox(height: 6),
        // ── Message de fin ────────────────────────────────────────────────────
        pw.Text(
          'Merci pour votre achat\nque Dieu vous bénisse !',
          style: const pw.TextStyle(fontSize: 9),
          textAlign: pw.TextAlign.center,
        ),
        pw.SizedBox(height: 12),
      ],
    );
  }

  static pw.Widget _caisseTicketManager({
    required String etablissement,
    required String numero,
    required List<({String produit, int quantite, int prixUnitaire})> lignes,
    required int total,
    required String modePaiement,
    required DateTime date,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        // ── En-tête ──────────────────────────────────────────────────────────
        pw.Text(
          'LA CAPITALE',
          style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          textAlign: pw.TextAlign.center,
        ),
        pw.SizedBox(height: 2),
        pw.Text('+228 97 39 58 16 / 97 28 14 14',
            style: const pw.TextStyle(fontSize: 9), textAlign: pw.TextAlign.center),
        pw.Text('Caisse N°1 : Gérant',
            style: const pw.TextStyle(fontSize: 9), textAlign: pw.TextAlign.center),
        pw.Divider(thickness: 0.5),
        // ── Infos commande (2 colonnes) ───────────────────────────────────────
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Billet N° : $numero', style: const pw.TextStyle(fontSize: 9)),
            pw.Text(_ddmmyyyy(date), style: const pw.TextStyle(fontSize: 9)),
          ],
        ),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('', style: const pw.TextStyle(fontSize: 9)),
            pw.Text(_hhmm(date), style: const pw.TextStyle(fontSize: 9)),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Divider(thickness: 0.5),
        // ── En-tête tableau ───────────────────────────────────────────────────
        pw.Row(
          children: [
            pw.Expanded(
                flex: 5,
                child: pw.Text('Article',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))),
            pw.Container(
                width: 18,
                child: pw.Text('Qté',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                    textAlign: pw.TextAlign.center)),
            pw.Expanded(
                flex: 3,
                child: pw.Text('P.U.',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                    textAlign: pw.TextAlign.right)),
            pw.Expanded(
                flex: 3,
                child: pw.Text('Total',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                    textAlign: pw.TextAlign.right)),
          ],
        ),
        pw.Divider(thickness: 0.5),
        // ── Lignes articles ───────────────────────────────────────────────────
        for (final l in lignes)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 1),
            child: pw.Row(
              children: [
                pw.Expanded(
                    flex: 5,
                    child: pw.Text(l.produit, style: const pw.TextStyle(fontSize: 9))),
                pw.Container(
                    width: 18,
                    child: pw.Text('${l.quantite}',
                        style: const pw.TextStyle(fontSize: 9),
                        textAlign: pw.TextAlign.center)),
                pw.Expanded(
                    flex: 3,
                    child: pw.Text(
                        l.prixUnitaire > 0 ? _fmt(l.prixUnitaire) : '-',
                        style: const pw.TextStyle(fontSize: 9),
                        textAlign: pw.TextAlign.right)),
                pw.Expanded(
                    flex: 3,
                    child: pw.Text(
                        l.prixUnitaire > 0 ? _fmt(l.quantite * l.prixUnitaire) : '-',
                        style: const pw.TextStyle(fontSize: 9),
                        textAlign: pw.TextAlign.right)),
              ],
            ),
          ),
        pw.Divider(thickness: 0.5),
        pw.SizedBox(height: 4),
        // ── Total & paiement ──────────────────────────────────────────────────
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('TOTAL',
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.Text(_fmt(total),
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          ],
        ),
        pw.SizedBox(height: 2),
        pw.Text(_libelleMode(modePaiement), style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 10),
        // ── QR Code ───────────────────────────────────────────────────────────
        pw.BarcodeWidget(
          barcode: pw.Barcode.qrCode(),
          data: numero,
          width: 72,
          height: 72,
        ),
        pw.SizedBox(height: 6),
        // ── Message de fin ────────────────────────────────────────────────────
        pw.Text(
          'Merci pour votre achat\nque Dieu vous bénisse !',
          style: const pw.TextStyle(fontSize: 9),
          textAlign: pw.TextAlign.center,
        ),
        pw.SizedBox(height: 12),
      ],
    );
  }
}

/// Formate un montant pour les tickets.
String _fmt(int v) => Fcfa.formater(v);

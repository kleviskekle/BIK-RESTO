import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../controllers/admin_providers.dart';

enum _Etat { attente, exportEnCours, exportTermine, nettoyageEnCours, nettoyageTermine }

/// Vue "Archivage" — export JSON des 2 derniers jours + nettoyage complet.
/// Réservée à l'admin. Le nettoyage n'est accessible qu'après une archive
/// confirmée dans la même session.
class VueArchivage extends ConsumerStatefulWidget {
  const VueArchivage({super.key});

  @override
  ConsumerState<VueArchivage> createState() => _VueArchivageState();
}

class _VueArchivageState extends ConsumerState<VueArchivage> {
  _Etat _etat = _Etat.attente;
  String? _cheminFichier;
  int _nbCommandes = 0;
  int _nbSupprimees = 0;
  String? _erreur;

  String? get _restaurantId => ref.read(filtreEtablissementProvider);

  // ── Export ────────────────────────────────────────────────────────────────

  Future<void> _exporter() async {
    setState(() {
      _etat = _Etat.exportEnCours;
      _erreur = null;
    });
    try {
      final repo = ref.read(adminRepositoryProvider);
      final data = await repo.archiverCommandes(restaurantId: _restaurantId, jours: 2);
      final chemin = await _sauvegarder(data);
      setState(() {
        _etat = _Etat.exportTermine;
        _cheminFichier = chemin;
        _nbCommandes = (data['nb_commandes'] as num? ?? 0).toInt();
      });
    } on Failure catch (f) {
      setState(() {
        _etat = _Etat.attente;
        _erreur = f.message;
      });
    } catch (e) {
      setState(() {
        _etat = _Etat.attente;
        _erreur = 'Erreur inattendue : $e';
      });
    }
  }

  Future<String> _sauvegarder(Map<String, dynamic> data) async {
    final dir = await getApplicationDocumentsDirectory();
    final dossier = Directory('${dir.path}/archives_bik');
    if (!dossier.existsSync()) await dossier.create(recursive: true);
    final horodatage = DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
    final fichier = File('${dossier.path}/archive_$horodatage.json');
    await fichier.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
      encoding: utf8,
      flush: true,
    );
    return fichier.path;
  }

  // ── Nettoyage ─────────────────────────────────────────────────────────────

  Future<void> _supprimerApresConfirmation() async {
    final restaurantId = _restaurantId;
    if (restaurantId == null) {
      setState(() => _erreur =
          'Sélectionnez un établissement précis avant de vider l\'historique.');
      return;
    }
    final confirme = await _dialogueConfirmation();
    if (confirme != true) return;

    setState(() {
      _etat = _Etat.nettoyageEnCours;
      _erreur = null;
    });
    try {
      final result =
          await ref.read(adminRepositoryProvider).supprimerHistorique(restaurantId);
      setState(() {
        _etat = _Etat.nettoyageTermine;
        _nbSupprimees = (result['nb_commandes_supprimees'] as num? ?? 0).toInt();
      });
    } on Failure catch (f) {
      setState(() {
        _etat = _Etat.exportTermine;
        _erreur = f.message;
      });
    } catch (e) {
      setState(() {
        _etat = _Etat.exportTermine;
        _erreur = 'Erreur inattendue : $e';
      });
    }
  }

  Future<bool?> _dialogueConfirmation() => showDialog<bool>(
        context: context,
        builder: (_) => const _DialogueSuppression(),
      );

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _carteArchive(),
          const SizedBox(height: 16),
          _carteNettoyage(),
        ],
      ),
    );
  }

  // ── Carte export ──────────────────────────────────────────────────────────

  Widget _carteArchive() => Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Neon.cyan.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.download_outlined, color: Neon.cyan, size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Archivage (export JSON)',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                        Text('Exporte les commandes des 2 derniers jours.',
                            style: TextStyle(fontSize: 12, color: Neon.gris)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_etat == _Etat.exportTermine || _etat == _Etat.nettoyageEnCours || _etat == _Etat.nettoyageTermine)
                _ResultatExport(chemin: _cheminFichier!, nbCommandes: _nbCommandes)
              else ...[
                if (_erreur != null && (_etat == _Etat.attente || _etat == _Etat.exportEnCours))
                  _BanniereErreur(_erreur!),
                if (_etat == _Etat.attente)
                  FilledButton.icon(
                    onPressed: _exporter,
                    icon: const Icon(Icons.archive_outlined, size: 18),
                    label: const Text('Exporter les 2 derniers jours'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Neon.cyan,
                      foregroundColor: Colors.black,
                      minimumSize: const Size.fromHeight(48),
                      textStyle:
                          const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  )
                else if (_etat == _Etat.exportEnCours)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                          SizedBox(width: 10),
                          Text('Exportation en cours…'),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      );

  // ── Carte nettoyage ───────────────────────────────────────────────────────

  Widget _carteNettoyage() {
    final restaurantId = _restaurantId;
    final peutNettoyer = _etat == _Etat.exportTermine && restaurantId != null;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: Neon.crimson.withValues(alpha: peutNettoyer ? 0.45 : 0.2),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Neon.crimson.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.delete_forever_outlined,
                      color: Neon.crimson.withValues(alpha: peutNettoyer ? 1 : 0.45),
                      size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nettoyage complet',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: peutNettoyer ? null : Neon.gris)),
                      const Text('Supprime DÉFINITIVEMENT tout l\'historique des commandes.',
                          style: TextStyle(fontSize: 12, color: Neon.gris)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!peutNettoyer && _etat != _Etat.nettoyageEnCours && _etat != _Etat.nettoyageTermine)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Neon.ambre.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Neon.ambre.withValues(alpha: 0.35)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, color: Neon.ambre, size: 16),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Effectuez d\'abord l\'export et sélectionnez un établissement.',
                        style: TextStyle(fontSize: 12, color: Neon.ambre),
                      ),
                    ),
                  ],
                ),
              ),
            if (_erreur != null && (_etat == _Etat.exportTermine)) _BanniereErreur(_erreur!),
            if (_etat == _Etat.nettoyageTermine)
              _ResultatNettoyage(_nbSupprimees),
            if (peutNettoyer) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _supprimerApresConfirmation,
                icon: const Icon(Icons.delete_forever, size: 18),
                label: const Text('Vider tout l\'historique'),
                style: FilledButton.styleFrom(
                  backgroundColor: Neon.crimson,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ],
            if (_etat == _Etat.nettoyageEnCours)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Neon.crimson)),
                      SizedBox(width: 10),
                      Text('Suppression en cours…'),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Résultats ─────────────────────────────────────────────────────────────────

class _ResultatExport extends StatelessWidget {
  const _ResultatExport({required this.chemin, required this.nbCommandes});
  final String chemin;
  final int nbCommandes;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Neon.emeraude.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Neon.emeraude.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.check_circle_outline, color: Neon.emeraude, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Archive créée — $nbCommandes commande${nbCommandes > 1 ? 's' : ''}',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600, color: Neon.emeraude),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(chemin,
                style: const TextStyle(fontSize: 11, color: Neon.gris, fontFamily: 'monospace')),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: chemin));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Chemin copié'), duration: Duration(seconds: 2)),
                );
              },
              icon: const Icon(Icons.copy, size: 14),
              label: const Text('Copier le chemin'),
              style: TextButton.styleFrom(
                foregroundColor: Neon.cyan,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      );
}

class _ResultatNettoyage extends StatelessWidget {
  const _ResultatNettoyage(this.nbSupprimees);
  final int nbSupprimees;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Neon.emeraude.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Neon.emeraude.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle_outline, color: Neon.emeraude, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Historique vidé — $nbSupprimees commande${nbSupprimees > 1 ? 's' : ''} supprimée${nbSupprimees > 1 ? 's' : ''}',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: Neon.emeraude),
              ),
            ),
          ],
        ),
      );
}

// ── Bannière d'erreur ─────────────────────────────────────────────────────────

class _BanniereErreur extends StatelessWidget {
  const _BanniereErreur(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.error.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(message,
                    style: TextStyle(
                        fontSize: 12, color: Theme.of(context).colorScheme.error)),
              ),
            ],
          ),
        ),
      );
}

// ── Dialogue de confirmation suppression ─────────────────────────────────────

class _DialogueSuppression extends StatefulWidget {
  const _DialogueSuppression();

  @override
  State<_DialogueSuppression> createState() => _DialogueSuppressionState();
}

class _DialogueSuppressionState extends State<_DialogueSuppression> {
  bool _confirme = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: Neon.crimson, size: 24),
          SizedBox(width: 10),
          Text('Suppression définitive', style: TextStyle(fontSize: 16)),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Neon.crimson.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Cette action supprime DÉFINITIVEMENT et IRRÉVERSIBLEMENT '
                'toutes les commandes, lignes et remises de cet établissement.',
                style: TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(height: 16),
            CheckboxListTile(
              value: _confirme,
              onChanged: (v) => setState(() => _confirme = v ?? false),
              title: const Text(
                'J\'ai vérifié l\'archive et je confirme la suppression',
                style: TextStyle(fontSize: 13),
              ),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _confirme ? () => Navigator.of(context).pop(true) : null,
          style: FilledButton.styleFrom(backgroundColor: Neon.crimson),
          child: const Text('Supprimer définitivement'),
        ),
      ],
    );
  }
}

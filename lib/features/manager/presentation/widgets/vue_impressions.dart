import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/printing/imprimante_config.dart';
import '../../../../core/printing/ticket_printer.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/domain/statut_commande.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/manager_entities.dart';
import '../controllers/manager_providers.dart';

final _fmt = DateFormat('HH:mm');

/// Nombre de commandes du jour (pour le badge dans la navigation).
final nbCommandesJourProvider = Provider.autoDispose<int>((ref) {
  return ref.watch(commandesManagerProvider).valueOrNull?.length ?? 0;
});

// ── Logique de fusion ─────────────────────────────────────────────────────────

/// Regroupe les lignes de [commandes] : même produitId → quantités sommées.
List<({String produit, int quantite, int prixUnitaire})> _fusionnerLignes(
    List<CommandeManager> commandes) {
  final map = <String, ({String produit, int quantite, int prixUnitaire})>{};
  for (final c in commandes) {
    for (final l in c.lignes) {
      final ex = map[l.produitId];
      map[l.produitId] = ex == null
          ? (produit: l.produit, quantite: l.quantite, prixUnitaire: l.prixUnitaire)
          : (produit: ex.produit, quantite: ex.quantite + l.quantite, prixUnitaire: ex.prixUnitaire);
    }
  }
  return map.values.toList();
}

/// "#8 · #12 · #15" ou id courts si pas de numéro.
String _refsCommandes(List<CommandeManager> commandes) =>
    commandes.map((c) => c.numero != null ? '#${c.numero}' : c.id.substring(0, 6)).join(' · ');

// ── Vue principale ────────────────────────────────────────────────────────────

/// Vue "Impressions" — toutes les commandes du jour, sans aucun filtre,
/// avec bouton Imprimer par commande et sélection multiple pour fusion.
class VueImpressions extends ConsumerStatefulWidget {
  const VueImpressions({super.key});

  @override
  ConsumerState<VueImpressions> createState() => _VueImpressionsState();
}

class _VueImpressionsState extends ConsumerState<VueImpressions> {
  final Set<String> _selection = {};

  void _toggle(String id) => setState(() {
        if (!_selection.remove(id)) _selection.add(id);
      });

  String get _nomEtablissement {
    final s = ref.read(sessionControllerProvider).valueOrNull;
    return s is EmployeConnecte ? s.restaurant.nom : 'BIK Resto';
  }

  void _ouvrirFusion(List<CommandeManager> toutes) {
    final sel = toutes.where((c) => _selection.contains(c.id)).toList();
    if (sel.length < 2) return;
    showDialog(
      context: context,
      builder: (_) => _DialogueFusion(
        commandes: sel,
        nomEtablissement: _nomEtablissement,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final commandes = ref.watch(commandesManagerProvider);

    return commandes.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (liste) {
        if (liste.isEmpty) {
          return const Center(
            child: Text('Aucune commande aujourd\'hui.', textAlign: TextAlign.center),
          );
        }
        return Stack(
          children: [
            RefreshIndicator(
              onRefresh: () => ref.refresh(commandesManagerProvider.future),
              child: ListView.separated(
                padding: EdgeInsets.fromLTRB(
                    12, 12, 12, _selection.length >= 2 ? 88 : 12),
                itemCount: liste.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) => _CarteImpression(
                  liste[i],
                  selectionne: _selection.contains(liste[i].id),
                  onToggleSelection: () => _toggle(liste[i].id),
                ),
              ),
            ),
            if (_selection.length >= 2)
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: _BarreFusion(
                  nb: _selection.length,
                  onFusionner: () => _ouvrirFusion(liste),
                  onAnnuler: () => setState(() => _selection.clear()),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ── Barre d'action fusion (bas d'écran) ──────────────────────────────────────

class _BarreFusion extends StatelessWidget {
  const _BarreFusion({
    required this.nb,
    required this.onFusionner,
    required this.onAnnuler,
  });
  final int nb;
  final VoidCallback onFusionner;
  final VoidCallback onAnnuler;

  @override
  Widget build(BuildContext context) => Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(16),
        color: Neon.carteHaute,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                tooltip: 'Désélectionner tout',
                onPressed: onAnnuler,
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '$nb reçu${nb > 1 ? 's' : ''} sélectionné${nb > 1 ? 's' : ''}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
              FilledButton.icon(
                onPressed: onFusionner,
                icon: const Icon(Icons.merge_type, size: 16),
                label: const Text('Fusionner & Imprimer'),
                style: FilledButton.styleFrom(
                  backgroundColor: Neon.emeraude,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  visualDensity: VisualDensity.compact,
                  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );
}

// ── Carte commande avec checkbox de sélection ────────────────────────────────

class _CarteImpression extends ConsumerStatefulWidget {
  const _CarteImpression(
    this.commande, {
    required this.selectionne,
    required this.onToggleSelection,
  });
  final CommandeManager commande;
  final bool selectionne;
  final VoidCallback onToggleSelection;

  @override
  ConsumerState<_CarteImpression> createState() => _CarteImpressionState();
}

class _CarteImpressionState extends ConsumerState<_CarteImpression> {
  bool _envoi = false;

  String get _nomEtablissement {
    final s = ref.read(sessionControllerProvider).valueOrNull;
    return s is EmployeConnecte ? s.restaurant.nom : 'BIK Resto';
  }

  Future<void> _imprimer() async {
    setState(() => _envoi = true);
    final c = widget.commande;
    final imprimante = ref.read(imprimanteProvider);
    try {
      await TicketPrinter.imprimerTicketCaisseManager(
        imprimante: imprimante,
        nomEtablissement: _nomEtablissement,
        numeroCommande: '${c.numero ?? c.id.substring(0, 8)}',
        lignes: [
          for (final l in c.lignes)
            (produit: l.produit, quantite: l.quantite, prixUnitaire: l.prixUnitaire),
        ],
        total: c.total,
        modePaiement: c.modePaiement?.code ?? 'en_attente',
        date: c.encaisseLe ?? c.creeLe,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(imprimante == null
              ? "Dialogue d'impression ouvert"
              : 'Ticket #${c.numero ?? '–'} envoyé'),
          duration: const Duration(seconds: 3),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Impression échouée : $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ));
      }
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.commande;
    final (couleur, libelleStatut) = _statutStyle(c);

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: widget.selectionne ? Neon.cyan : couleur.withValues(alpha: 0.35),
          width: widget.selectionne ? 2 : 1,
        ),
      ),
      color: widget.selectionne ? Neon.cyan.withValues(alpha: 0.06) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── En-tête ──────────────────────────────────────────────────────
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Checkbox de sélection pour la fusion
                Padding(
                  padding: const EdgeInsets.only(right: 10, top: 12),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: Checkbox(
                      value: widget.selectionne,
                      onChanged: (_) => widget.onToggleSelection(),
                      side: BorderSide(color: Neon.gris.withValues(alpha: 0.5)),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
                // Badge numéro
                Container(
                  constraints: const BoxConstraints(minWidth: 44),
                  height: 44,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: couleur.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    c.numero == null ? '–' : '#${c.numero}',
                    style: Neon.chiffres.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Neon.texte),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.serveuse ?? 'Inconnu',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(_fmt.format(c.creeLe),
                              style: const TextStyle(
                                  fontSize: 12, color: Neon.gris)),
                          const SizedBox(width: 6),
                          _Pilule(libelleStatut, couleur),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  Fcfa.formater(c.total),
                  style: Neon.chiffres.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Neon.texte),
                ),
              ],
            ),
            // ── Articles ─────────────────────────────────────────────────────
            if (c.lignes.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Divider(height: 1, thickness: 0.5),
              const SizedBox(height: 6),
              for (final l in c.lignes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 30,
                        child: Text('${l.quantite}×',
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Neon.gris)),
                      ),
                      Expanded(
                          child: Text(l.produit,
                              style: const TextStyle(
                                  fontSize: 12, color: Neon.texte))),
                      Text(
                        Fcfa.formater(l.sousTotal),
                        style: const TextStyle(fontSize: 12, color: Neon.gris),
                      ),
                    ],
                  ),
                ),
            ],
            // ── Bouton Imprimer ───────────────────────────────────────────────
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _envoi ? null : _imprimer,
                icon: _envoi
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.print, size: 16),
                label: const Text('Imprimer'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Dialogue de prévisualisation du ticket fusionné ──────────────────────────

class _DialogueFusion extends ConsumerStatefulWidget {
  const _DialogueFusion({
    required this.commandes,
    required this.nomEtablissement,
  });
  final List<CommandeManager> commandes;
  final String nomEtablissement;

  @override
  ConsumerState<_DialogueFusion> createState() => _DialogueFusionState();
}

class _DialogueFusionState extends ConsumerState<_DialogueFusion> {
  bool _envoi = false;

  List<({String produit, int quantite, int prixUnitaire})> get _lignes =>
      _fusionnerLignes(widget.commandes);

  int get _total => widget.commandes.fold(0, (s, c) => s + c.total);

  String get _refs => _refsCommandes(widget.commandes);

  Future<void> _imprimer() async {
    setState(() => _envoi = true);
    final imprimante = ref.read(imprimanteProvider);
    try {
      await TicketPrinter.imprimerTicketCaisseManager(
        imprimante: imprimante,
        nomEtablissement: widget.nomEtablissement,
        numeroCommande: 'Regroupé — $_refs',
        lignes: _lignes,
        total: _total,
        modePaiement: 'en_attente',
        date: DateTime.now(),
      );
      if (mounted) Navigator.of(context).pop();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Reçu regroupé imprimé'),
          duration: Duration(seconds: 3),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Impression échouée : $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ));
      }
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final lignes = _lignes;
    final total = _total;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── En-tête ──────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 12, 0),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Neon.emeraude.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.merge_type, color: Neon.emeraude, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Reçu regroupé',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        Text(
                          'Commandes $_refs',
                          style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 24, indent: 20, endIndent: 20),

            // ── Tableau articles fusionnés ─────────────────────────────────
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // En-tête colonnes
                    const Row(
                      children: [
                        Expanded(
                            flex: 5,
                            child: Text('Article',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Neon.gris))),
                        SizedBox(
                            width: 36,
                            child: Text('Qté',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Neon.gris))),
                        Expanded(
                            flex: 3,
                            child: Text('Sous-total',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Neon.gris))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Divider(height: 1, thickness: 0.5),
                    const SizedBox(height: 6),
                    for (final l in lignes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                                flex: 5,
                                child: Text(l.produit,
                                    style: const TextStyle(fontSize: 13))),
                            SizedBox(
                              width: 36,
                              child: Text(
                                '${l.quantite}×',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Neon.gris),
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text(
                                Fcfa.formater(l.quantite * l.prixUnitaire),
                                textAlign: TextAlign.right,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),

            // ── Total + bouton impression ──────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                children: [
                  const Divider(height: 16, thickness: 1),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'TOTAL (${widget.commandes.length} commandes)',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        Fcfa.formater(total),
                        style: Neon.chiffres.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Neon.emeraude),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _envoi ? null : _imprimer,
                      icon: _envoi
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.black),
                            )
                          : const Icon(Icons.print, size: 18),
                      label: const Text('Imprimer le reçu unique'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Neon.emeraude,
                        foregroundColor: Colors.black,
                        minimumSize: const Size.fromHeight(50),
                        textStyle: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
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
}

// ── Helpers ───────────────────────────────────────────────────────────────────

(Color, String) _statutStyle(CommandeManager c) {
  if (c.annulee) return (Neon.crimson, 'Annulée');
  if (c.encaissee) return (Neon.emeraude, c.modePaiement?.libelle ?? 'Payée');
  return switch (c.statut) {
    StatutCommande.enCuisine => (const Color(0xFFEAB308), 'En cuisine'),
    StatutCommande.prete => (Neon.emeraude, 'Prête'),
    StatutCommande.recuperee => (const Color(0xFF3B82F6), 'Récupérée'),
    StatutCommande.servie => (const Color(0xFF3B82F6), 'Servie'),
    _ => (Neon.ambre, 'À encaisser'),
  };
}

class _Pilule extends StatelessWidget {
  const _Pilule(this.texte, this.couleur);
  final String texte;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: couleur.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: couleur.withValues(alpha: 0.55)),
        ),
        child: Text(texte,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, color: couleur)),
      );
}

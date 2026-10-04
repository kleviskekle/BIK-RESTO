import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/printing/imprimante_config.dart';
import '../../../../shared/domain/statut_commande.dart';
import '../../../../core/printing/ticket_printer.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/manager_entities.dart';
import '../controllers/manager_providers.dart';

final _fmt = DateFormat('HH:mm');

/// Nombre de commandes du jour (pour le badge dans la navigation).
final nbCommandesJourProvider = Provider.autoDispose<int>((ref) {
  return ref.watch(commandesManagerProvider).valueOrNull?.length ?? 0;
});

/// Vue "Impressions" — toutes les commandes du jour, sans aucun filtre,
/// avec un bouton Imprimer par commande.
class VueImpressions extends ConsumerWidget {
  const VueImpressions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commandes = ref.watch(commandesManagerProvider);

    return commandes.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (liste) {
        if (liste.isEmpty) {
          return const Center(
            child: Text('Aucune commande aujourd\'hui.',
                textAlign: TextAlign.center),
          );
        }
        return RefreshIndicator(
          onRefresh: () => ref.refresh(commandesManagerProvider.future),
          child: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: liste.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) => _CarteImpression(liste[i]),
          ),
        );
      },
    );
  }
}

// ── Carte commande avec bouton Imprimer ──────────────────────────────────────

class _CarteImpression extends ConsumerStatefulWidget {
  const _CarteImpression(this.commande);
  final CommandeManager commande;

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
              ? 'Dialogue d\'impression ouvert'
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
        side: BorderSide(color: couleur.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── En-tête : numéro · heure · serveur · statut · montant ──────────
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                              style:
                                  const TextStyle(fontSize: 12, color: Neon.gris)),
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
            // ── Articles ──────────────────────────────────────────────────────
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

// ── Helpers ──────────────────────────────────────────────────────────────────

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

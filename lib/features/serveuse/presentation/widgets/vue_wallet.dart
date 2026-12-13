import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/wallet.dart';
import '../controllers/suggestion_providers.dart';

/// Ouvre la feuille de wallet de l'employé connecté.
void ouvrirWallet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Neon.carte,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const VueWallet(),
  );
}

/// Feuille « Mon wallet » : solde de commissions + historique.
class VueWallet extends ConsumerWidget {
  const VueWallet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(walletProvider);
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      expand: false,
      builder: (_, ctrl) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── En-tête solde ───────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: etat.when(
              loading: () => const _SoldeLoading(),
              error: (_, __) => const _SoldeErreur(),
              data: (w) => _SoldeHeader(wallet: w),
            ),
          ),
          const Divider(height: 1, color: Neon.bordure),

          // ── Historique ──────────────────────────────────────────────────
          Expanded(
            child: etat.when(
              loading: () =>
                  const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('$e',
                      style: const TextStyle(color: Neon.gris),
                      textAlign: TextAlign.center),
                ),
              ),
              data: (w) => w.transactions.isEmpty
                  ? const _Vide()
                  : ListView.separated(
                      controller: ctrl,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: w.transactions.length,
                      separatorBuilder: (_, __) => const Divider(
                          height: 1,
                          color: Neon.bordure,
                          indent: 56,
                          endIndent: 20),
                      itemBuilder: (_, i) =>
                          _LigneTransaction(transaction: w.transactions[i]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// En-tête solde
// ─────────────────────────────────────────────────────────────────────────────

class _SoldeHeader extends StatelessWidget {
  const _SoldeHeader({required this.wallet});
  final WalletSolde wallet;

  @override
  Widget build(BuildContext context) {
    final solde   = wallet.solde;
    final today   = wallet.commissionsAujourdhui;
    final positif = solde >= 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.savings_rounded,
                color: positif ? Neon.emeraude : Neon.crimson, size: 22),
            const SizedBox(width: 10),
            const Text(
              'Mon wallet',
              style: TextStyle(
                  color: Neon.texte, fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: positif
                  ? [
                      Neon.emeraude.withValues(alpha: 0.14),
                      Neon.emeraude.withValues(alpha: 0.04)
                    ]
                  : [
                      Neon.crimson.withValues(alpha: 0.14),
                      Neon.crimson.withValues(alpha: 0.04)
                    ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: positif
                  ? Neon.emeraude.withValues(alpha: 0.28)
                  : Neon.crimson.withValues(alpha: 0.28),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Solde actuel',
                style: TextStyle(color: Neon.gris, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Text(
                Fcfa.formater(solde),
                style: TextStyle(
                  color: positif ? Neon.emeraude : Neon.crimson,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Commissions de vente',
                style: TextStyle(color: Neon.gris, fontSize: 12),
              ),
              // ── Résumé du jour ───────────────────────────────────────
              if (today > 0) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Neon.emeraude.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.today_rounded,
                          size: 14, color: Neon.emeraude),
                      const SizedBox(width: 6),
                      Text(
                        'Aujourd\'hui : +${Fcfa.formater(today)}',
                        style: const TextStyle(
                          color: Neon.emeraude,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SoldeLoading extends StatelessWidget {
  const _SoldeLoading();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.savings_rounded, color: Neon.gris, size: 22),
            SizedBox(width: 10),
            Text('Mon wallet',
                style: TextStyle(
                    color: Neon.texte,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          height: 100,
          decoration: BoxDecoration(
            color: Neon.carteHaute,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Center(child: CircularProgressIndicator()),
        ),
      ],
    );
  }
}

class _SoldeErreur extends StatelessWidget {
  const _SoldeErreur();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 24),
      child: Text('Impossible de charger le wallet.',
          style: TextStyle(color: Neon.gris), textAlign: TextAlign.center),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Ligne transaction
// ─────────────────────────────────────────────────────────────────────────────

final _dateFormat = DateFormat('dd/MM/yy HH:mm', 'fr');

class _LigneTransaction extends StatelessWidget {
  const _LigneTransaction({required this.transaction});
  final WalletTransaction transaction;

  @override
  Widget build(BuildContext context) {
    final credit = transaction.estCredit;
    final couleur = credit ? Neon.emeraude : Neon.crimson;
    final icone = switch (transaction.type) {
      WalletTransactionType.retrait => Icons.arrow_downward_rounded,
      WalletTransactionType.ajustement => Icons.tune_rounded,
      WalletTransactionType.commission => Icons.star_rounded,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: couleur.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icone, color: couleur, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  transaction.description,
                  style: const TextStyle(
                    color: Neon.texte,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  _dateFormat.format(transaction.creeLe),
                  style: const TextStyle(color: Neon.gris, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '${credit ? '+' : ''}${Fcfa.formater(transaction.montantFcfa)}',
            style: TextStyle(
              color: couleur,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _Vide extends StatelessWidget {
  const _Vide();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.savings_outlined, size: 56, color: Neon.gris),
            SizedBox(height: 16),
            Text(
              "Aucune commission pour l'instant",
              style: TextStyle(
                  color: Neon.gris, fontSize: 15, fontWeight: FontWeight.w500),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 8),
            Text(
              'Proposez des articles à vos clients\npour gagner des commissions.',
              style: TextStyle(color: Neon.gris, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// Bouton wallet à intégrer dans la barre d'actions de la page de commande.
/// Affiche un badge vert avec le cumul des commissions du jour quand > 0.
class BoutonWallet extends ConsumerWidget {
  const BoutonWallet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = ref.watch(walletProvider.select((e) => e.valueOrNull));
    final today = wallet?.commissionsAujourdhui ?? 0;
    final aCommissionDuJour = today > 0;

    return Badge(
      isLabelVisible: aCommissionDuJour,
      backgroundColor: Neon.emeraude,
      textStyle: const TextStyle(
        fontSize: 9,
        fontWeight: FontWeight.w700,
        color: Colors.black,
      ),
      label: aCommissionDuJour
          ? Text(Fcfa.compacter(today))
          : null,
      child: IconButton(
        tooltip: aCommissionDuJour
            ? 'Mon wallet — +${Fcfa.formater(today)} aujourd\'hui'
            : 'Mon wallet',
        icon: const Icon(Icons.savings_outlined),
        onPressed: () => ouvrirWallet(context),
      ),
    );
  }
}

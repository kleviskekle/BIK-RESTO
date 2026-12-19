import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/wallet.dart';
import '../controllers/pourboire_providers.dart';
import '../controllers/suggestion_providers.dart';
import 'vue_pourboire.dart';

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

/// Feuille « Mon wallet » : deux soldes séparés, choisis par un sélecteur.
/// - Commissions : ventes suggérées du Menu Top ;
/// - Pourboire : montant fixe par produit vendu (réglé par le manager).
class VueWallet extends ConsumerStatefulWidget {
  const VueWallet({super.key});

  @override
  ConsumerState<VueWallet> createState() => _VueWalletState();
}

class _VueWalletState extends ConsumerState<VueWallet> {
  int _onglet = 0;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      expand: false,
      builder: (_, ctrl) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.star_rounded, size: 18),
                  label: Text('Commissions'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.volunteer_activism_rounded, size: 18),
                  label: Text('Pourboire'),
                ),
              ],
              selected: {_onglet},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _onglet = s.first),
            ),
          ),
          Expanded(
            child: _onglet == 0
                ? _VueCommissions(controleur: ctrl)
                : VuePourboire(controleur: ctrl),
          ),
        ],
      ),
    );
  }
}

/// Onglet « Commissions » : solde de commissions + historique.
class _VueCommissions extends ConsumerWidget {
  const _VueCommissions({required this.controleur});
  final ScrollController controleur;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(walletProvider);
    final ctrl = controleur;
    return Column(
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
          Divider(height: 1, color: Neon.bordure),

          // ── Historique ──────────────────────────────────────────────────
          Expanded(
            child: etat.when(
              loading: () =>
                  const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('$e',
                      style: TextStyle(color: Neon.gris),
                      textAlign: TextAlign.center),
                ),
              ),
              data: (w) => w.transactions.isEmpty
                  ? const _Vide()
                  : ListView.separated(
                      controller: ctrl,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: w.transactions.length,
                      separatorBuilder: (_, __) => Divider(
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
    final positif = solde >= 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.savings_rounded,
                color: positif ? Neon.emeraude : Neon.crimson, size: 22),
            const SizedBox(width: 10),
            Text(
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
              Text(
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
              Text(
                'Commissions de vente',
                style: TextStyle(color: Neon.gris, fontSize: 12),
              ),
              const SizedBox(height: 12),
              _ResumeJour(wallet: wallet),
            ],
          ),
        ),
      ],
    );
  }
}

/// Compteur du jour : crédité (encaissé), en attente d'encaissement et
/// progression vers l'objectif journalier.
class _ResumeJour extends StatelessWidget {
  const _ResumeJour({required this.wallet});
  final WalletSolde wallet;

  @override
  Widget build(BuildContext context) {
    final today = wallet.commissionsAujourdhui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _Puce(
              icone: Icons.today_rounded,
              couleur: Neon.emeraude,
              texte: "Aujourd'hui : +${Fcfa.formater(today)}"
                  '${wallet.nbVentesJour > 0 ? ' · ${wallet.nbVentesJour} vente${wallet.nbVentesJour > 1 ? 's' : ''}' : ''}',
            ),
            if (wallet.enAttenteFcfa > 0)
              _Puce(
                icone: Icons.hourglass_top_rounded,
                couleur: Neon.ambre,
                texte: 'En attente : +${Fcfa.formater(wallet.enAttenteFcfa)}',
              ),
          ],
        ),
        if (wallet.enAttenteFcfa > 0) ...[
          const SizedBox(height: 6),
          Text(
            "Les commissions en attente sont créditées à l'encaissement "
            'et annulées si l\'article est retiré.',
            style: TextStyle(color: Neon.gris, fontSize: 11),
          ),
        ],
        if (wallet.aObjectif) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: wallet.progressionObjectif,
                    minHeight: 6,
                    backgroundColor: Neon.bordure,
                    color: Neon.emeraude,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${Fcfa.formater(today)} / ${Fcfa.formater(wallet.objectifJourFcfa)}',
                style: TextStyle(color: Neon.gris, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            wallet.messageObjectif,
            style: TextStyle(
              color: wallet.objectifAtteint ? Neon.emeraude : Neon.texte,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}

class _Puce extends StatelessWidget {
  const _Puce({required this.icone, required this.couleur, required this.texte});
  final IconData icone;
  final Color couleur;
  final String texte;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 14, color: couleur),
          const SizedBox(width: 6),
          Text(
            texte,
            style: TextStyle(color: couleur, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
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
        Row(
          children: [
            Icon(Icons.savings_rounded, color: Neon.gris, size: 22),
            const SizedBox(width: 10),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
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
      WalletTransactionType.extourne => Icons.undo_rounded,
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
                  style: TextStyle(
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
                  style: TextStyle(color: Neon.gris, fontSize: 11),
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.savings_outlined, size: 56, color: Neon.gris),
            const SizedBox(height: 16),
            Text(
              "Aucune commission pour l'instant",
              style: TextStyle(
                  color: Neon.gris, fontSize: 15, fontWeight: FontWeight.w500),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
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
/// Compteur discret : badge vert = commissions créditées aujourd'hui, anneau
/// = progression vers l'objectif du jour (rafraîchi en temps réel).
class BoutonWallet extends ConsumerWidget {
  const BoutonWallet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = ref.watch(walletProvider.select((e) => e.valueOrNull));
    final pourboireJour =
        ref.watch(pourboireProvider.select((e) => e.valueOrNull?.jourFcfa ?? 0));
    final today = wallet?.commissionsAujourdhui ?? 0;
    final aCommissionDuJour = today > 0;
    final aObjectif = wallet?.aObjectif ?? false;

    final infobulle = StringBuffer('Mon wallet');
    if (aCommissionDuJour) infobulle.write(" — +${Fcfa.formater(today)} aujourd'hui");
    if ((wallet?.enAttenteFcfa ?? 0) > 0) {
      infobulle.write(' (+${Fcfa.formater(wallet!.enAttenteFcfa)} en attente)');
    }
    if (pourboireJour > 0) {
      infobulle.write("\nPourboire : +${Fcfa.formater(pourboireJour)} aujourd'hui");
    }
    if (aObjectif) infobulle.write('\n${wallet!.messageObjectif}');

    return Badge(
      isLabelVisible: aCommissionDuJour,
      backgroundColor: Neon.emeraude,
      textStyle: const TextStyle(
        fontSize: 9,
        fontWeight: FontWeight.w700,
        color: Colors.black,
      ),
      label: aCommissionDuJour ? Text(Fcfa.compacter(today)) : null,
      child: IconButton(
        tooltip: infobulle.toString(),
        icon: aObjectif
            ? SizedBox(
                width: 28,
                height: 28,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: wallet!.progressionObjectif,
                      strokeWidth: 2.5,
                      backgroundColor: Neon.bordure,
                      color: Neon.emeraude,
                    ),
                    const Icon(Icons.savings_outlined, size: 16),
                  ],
                ),
              )
            : const Icon(Icons.savings_outlined),
        onPressed: () => ouvrirWallet(context),
      ),
    );
  }
}

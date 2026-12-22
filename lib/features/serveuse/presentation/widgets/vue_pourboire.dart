import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/pourboire.dart';
import '../controllers/pourboire_providers.dart';

final _dateFormat = DateFormat('dd/MM/yy HH:mm', 'fr');

/// Onglet « Pourboire » du wallet : solde à recevoir, gain du jour et
/// relevé. Séparé des commissions du Menu Top.
class VuePourboire extends ConsumerWidget {
  const VuePourboire({super.key, required this.controleur});

  final ScrollController controleur;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(pourboireProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: etat.when(
            loading: () => Container(
              height: 120,
              decoration: BoxDecoration(
                color: Neon.carteHaute,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Center(child: CircularProgressIndicator()),
            ),
            error: (_, __) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text('Impossible de charger le pourboire.',
                  style: TextStyle(color: Neon.gris), textAlign: TextAlign.center),
            ),
            data: (p) => _EnTetePourboire(pourboire: p),
          ),
        ),
        Divider(height: 1, color: Neon.bordure),
        Expanded(
          child: etat.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('$e', style: TextStyle(color: Neon.gris), textAlign: TextAlign.center),
              ),
            ),
            data: (p) => p.transactions.isEmpty
                ? _Vide(montantParProduit: p.actif ? p.restaurant.montantParProduit : 0)
                : ListView.separated(
                    controller: controleur,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: p.transactions.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: Neon.bordure, indent: 56, endIndent: 20),
                    itemBuilder: (_, i) => _Ligne(transaction: p.transactions[i]),
                  ),
          ),
        ),
      ],
    );
  }
}

class _EnTetePourboire extends StatelessWidget {
  const _EnTetePourboire({required this.pourboire});
  final PourboireSolde pourboire;

  @override
  Widget build(BuildContext context) {
    final p = pourboire;
    const couleur = Neon.ambre;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [couleur.withValues(alpha: 0.14), couleur.withValues(alpha: 0.04)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: couleur.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Pourboire à recevoir', style: TextStyle(color: Neon.gris, fontSize: 12)),
          const SizedBox(height: 6),
          Text(
            Fcfa.formater(p.solde),
            style: const TextStyle(
              color: couleur,
              fontSize: 32,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _Puce(
                icone: Icons.today_rounded,
                texte: "Aujourd'hui : +${Fcfa.formater(p.jourFcfa)}"
                    '${p.produitsJour > 0 ? ' · ${p.produitsJour} produit${p.produitsJour > 1 ? 's' : ''}' : ''}',
              ),
            ],
          ),
          if (p.separe) ...[
            const SizedBox(height: 12),
            _LignePart(titre: 'Restaurant', icone: Icons.restaurant_rounded, unite: 'produit', part: p.restaurant),
            const SizedBox(height: 10),
            _LignePart(titre: 'Bière', icone: Icons.sports_bar_rounded, unite: 'bière', part: p.biere!),
            const SizedBox(height: 8),
            Text(
              "Les deux parts s'additionnent dans votre pourboire, crédité à l'encaissement.",
              style: TextStyle(color: Neon.gris, fontSize: 11),
            ),
          ] else ...[
            if (p.montantParProduit > 0 && p.aPalier) ...[
              const SizedBox(height: 12),
              _Palier(part: p.restaurant, unite: 'produit'),
            ],
            if (p.montantParProduit > 0 && p.aPalierPrix) ...[
              const SizedBox(height: 8),
              Text(
                'Produits à partir de ${Fcfa.formater(p.seuilPrix)} : '
                '${Fcfa.formater(p.montantProduitCher)} par produit.',
                style: const TextStyle(color: Neon.ambre, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              p.montantParProduit <= 0
                  ? 'Le pourboire par produit est désactivé pour le moment.'
                  : p.aPalier
                      ? '${Fcfa.formater(p.montantParProduit)} par produit, puis '
                          '${Fcfa.formater(p.montantAuDela)} au-delà de '
                          "${p.palierProduits} produits dans la journée. Crédité à l'encaissement."
                      : '${Fcfa.formater(p.montantParProduit)} par produit vendu, '
                          "crédité à l'encaissement de la commande.",
              style: TextStyle(color: Neon.gris, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

/// Une part du pourboire (restaurant ou bière) : gagné aujourd'hui, règle et
/// progression vers son palier du jour.
class _LignePart extends StatelessWidget {
  const _LignePart({required this.titre, required this.icone, required this.unite, required this.part});
  final String titre;
  final IconData icone;
  final String unite;
  final PartPourboire part;

  @override
  Widget build(BuildContext context) {
    final p = part;
    final regle = !p.actif
        ? 'Pas de pourboire sur cette part pour le moment.'
        : [
            '${Fcfa.formater(p.montantParProduit)} par $unite',
            if (p.aPalier) 'puis ${Fcfa.formater(p.montantAuDela)} après ${p.palierProduits}',
            if (p.aPalierPrix) '${Fcfa.formater(p.montantProduitCher)} dès ${Fcfa.formater(p.seuilPrix)}',
          ].join(' · ');
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Neon.ambre.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, size: 16, color: Neon.ambre),
              const SizedBox(width: 6),
              Text(titre, style: TextStyle(color: Neon.texte, fontSize: 13, fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(
                "+${Fcfa.formater(p.jourFcfa)} aujourd'hui",
                style: const TextStyle(color: Neon.ambre, fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(regle, style: TextStyle(color: Neon.gris, fontSize: 11)),
          if (p.actif && p.aPalier) ...[
            const SizedBox(height: 8),
            _Palier(part: p, unite: unite),
          ],
        ],
      ),
    );
  }
}

/// Barre de progression vers le palier du jour d'une part.
class _Palier extends StatelessWidget {
  const _Palier({required this.part, required this.unite});
  final PartPourboire part;
  final String unite;

  @override
  Widget build(BuildContext context) {
    final p = part;
    final atteint = p.palierAtteint;
    final n = p.restantAvantPalier;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: p.progressionPalier,
                  minHeight: 6,
                  backgroundColor: Neon.bordure,
                  color: atteint ? Neon.emeraude : Neon.ambre,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '${p.produitsJour.clamp(0, 99999)} / ${p.palierProduits}',
              style: TextStyle(color: Neon.gris, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          atteint
              ? 'Palier atteint : ${Fcfa.formater(p.montantAuDela)} par $unite pour le reste de la journée'
              : 'Plus que $n $unite${n > 1 ? 's' : ''} pour passer à '
                  '${Fcfa.formater(p.montantAuDela)} par $unite',
          style: TextStyle(
            color: atteint ? Neon.emeraude : Neon.texte,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _Puce extends StatelessWidget {
  const _Puce({required this.icone, required this.texte});
  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) {
    const couleur = Neon.ambre;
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
          Text(texte,
              style: const TextStyle(color: couleur, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _Ligne extends StatelessWidget {
  const _Ligne({required this.transaction});
  final PourboireTransaction transaction;

  @override
  Widget build(BuildContext context) {
    final t = transaction;
    final couleur = switch (t.type) {
      PourboireTransactionType.pourboire => Neon.emeraude,
      PourboireTransactionType.annulation => Neon.crimson,
      PourboireTransactionType.paiement => Neon.cyan,
      PourboireTransactionType.ajustement => t.estCredit ? Neon.emeraude : Neon.crimson,
    };
    final icone = switch (t.type) {
      PourboireTransactionType.pourboire => Icons.volunteer_activism_rounded,
      PourboireTransactionType.annulation => Icons.undo_rounded,
      PourboireTransactionType.paiement => Icons.payments_rounded,
      PourboireTransactionType.ajustement => Icons.tune_rounded,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: couleur.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: Icon(icone, color: couleur, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.description,
                  style: TextStyle(color: Neon.texte, fontSize: 13, fontWeight: FontWeight.w600),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    _dateFormat.format(t.creeLe),
                    if (t.aDeuxParts)
                      'restaurant ${Fcfa.formater(t.montantRestaurantFcfa)} · bière ${Fcfa.formater(t.montantBiereFcfa)}',
                  ].join(' · '),
                  style: TextStyle(color: Neon.gris, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '${t.estCredit ? '+' : ''}${Fcfa.formater(t.montantFcfa)}',
            style: TextStyle(color: couleur, fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _Vide extends StatelessWidget {
  const _Vide({required this.montantParProduit});
  final int montantParProduit;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.volunteer_activism_outlined, size: 56, color: Neon.gris),
            const SizedBox(height: 16),
            Text(
              "Aucun pourboire pour l'instant",
              style: TextStyle(color: Neon.gris, fontSize: 15, fontWeight: FontWeight.w500),
              textAlign: TextAlign.center,
            ),
            if (montantParProduit > 0) ...[
              const SizedBox(height: 8),
              Text(
                'Chaque produit vendu vous rapporte ${Fcfa.formater(montantParProduit)}.',
                style: TextStyle(color: Neon.gris, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

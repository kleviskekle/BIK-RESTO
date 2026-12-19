import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/pourboires_equipe.dart';
import '../controllers/pourboires_equipe_providers.dart';

final _dateFormat = DateFormat('dd/MM à HH:mm', 'fr');

// ═════════════════════════════════════════════════════════════════════════════
// Section « Pourboires » : montant par produit vendu, solde de chaque serveuse,
// remise du pourboire (le solde redescend d'autant).
// ═════════════════════════════════════════════════════════════════════════════

class VuePourboires extends ConsumerWidget {
  const VuePourboires({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(pourboiresEquipeProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(pourboiresEquipeProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: etat.when(
          loading: () => const [
            Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
          error: (e, _) => [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                children: [
                  Icon(Icons.error_outline, size: 40, color: Neon.gris),
                  const SizedBox(height: 10),
                  Text('$e', style: TextStyle(color: Neon.gris), textAlign: TextAlign.center),
                  TextButton(
                    onPressed: () => ref.invalidate(pourboiresEquipeProvider),
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            ),
          ],
          data: (p) => _contenu(context, ref, p),
        ),
      ),
    );
  }

  List<Widget> _contenu(BuildContext context, WidgetRef ref, PourboiresEquipe p) {
    return [
      _Carte(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pourboire par produit vendu',
                      style: TextStyle(color: Neon.gris, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(
                    p.montantParProduit > 0 ? Fcfa.formater(p.montantParProduit) : 'Désactivé',
                    style: TextStyle(color: Neon.texte, fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Crédité à la serveuse à l'encaissement de chaque commande, "
                    'retiré si la commande est annulée.',
                    style: TextStyle(color: Neon.gris, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => _modifierMontant(context, ref, p.montantParProduit),
              child: const Text('Modifier'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(child: _Chiffre(libelle: 'À remettre', valeur: p.totalSolde, couleur: Neon.ambre)),
          const SizedBox(width: 10),
          Expanded(child: _Chiffre(libelle: "Gagné aujourd'hui", valeur: p.totalJour, couleur: Neon.emeraude)),
        ],
      ),
      const SizedBox(height: 16),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text('SERVEUSES',
            style: TextStyle(color: Neon.gris, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
      ),
      if (p.serveuses.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text('Aucune serveuse active dans cet établissement.',
              style: TextStyle(color: Neon.gris), textAlign: TextAlign.center),
        ),
      for (final s in p.serveuses) _CarteServeuse(serveuse: s),
    ];
  }

  Future<void> _modifierMontant(BuildContext context, WidgetRef ref, int actuel) async {
    final ctrl = TextEditingController(text: '$actuel');
    final montant = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pourboire par produit'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            suffixText: 'FCFA',
            helperText: "0 = désactivé. S'applique aux prochaines commandes encaissées.",
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (montant == null || !context.mounted) return;
    try {
      await ref.read(pourboiresEquipeRepositoryProvider).enregistrerMontant(montant);
      ref.invalidate(pourboiresEquipeProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(montant > 0
              ? 'Pourboire réglé à ${Fcfa.formater(montant)} par produit'
              : 'Pourboire par produit désactivé'),
          backgroundColor: Neon.emeraude,
        ));
      }
    } on Failure catch (f) {
      if (context.mounted) _erreur(context, f.message);
    }
  }
}

class _CarteServeuse extends ConsumerWidget {
  const _CarteServeuse({required this.serveuse});
  final PourboireServeuse serveuse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = serveuse;
    final details = [
      "Aujourd'hui +${Fcfa.formater(s.jourFcfa)}"
          '${s.produitsJour > 0 ? ' (${s.produitsJour} produit${s.produitsJour > 1 ? 's' : ''})' : ''}',
      '7 jours +${Fcfa.formater(s.semaineFcfa)}',
      if (s.dernierPaiementLe != null) 'Dernière remise le ${_dateFormat.format(s.dernierPaiementLe!)}',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _Carte(
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: Neon.ambre.withValues(alpha: 0.15),
              child: Text(
                s.nom.isEmpty ? '?' : s.nom.characters.first.toUpperCase(),
                style: const TextStyle(color: Neon.ambre, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.actif ? s.nom : '${s.nom} (inactive)',
                    style: TextStyle(color: Neon.texte, fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(details.join(' · '), style: TextStyle(color: Neon.gris, fontSize: 11)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  Fcfa.formater(s.solde),
                  style: const TextStyle(color: Neon.ambre, fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                FilledButton.tonal(
                  onPressed: s.solde > 0 ? () => _remettre(context, ref) : null,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Text('Remettre'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Le manager remet le pourboire en main propre : on l'enregistre pour que
  /// le solde de la serveuse redescende d'autant.
  Future<void> _remettre(BuildContext context, WidgetRef ref) async {
    final s = serveuse;
    final ctrl = TextEditingController(text: '${s.solde}');
    final montant = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remettre le pourboire de ${s.nom}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('À remettre : ${Fcfa.formater(s.solde)}'),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Montant remis',
                suffixText: 'FCFA',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)),
            child: const Text('Confirmer la remise'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (montant == null || montant <= 0 || !context.mounted) return;
    try {
      final reste = await ref
          .read(pourboiresEquipeRepositoryProvider)
          .payer(utilisateurId: s.id, montant: montant);
      ref.invalidate(pourboiresEquipeProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${Fcfa.formater(montant)} remis à ${s.nom}. '
              'Reste : ${Fcfa.formater(reste)}'),
          backgroundColor: Neon.emeraude,
        ));
      }
    } on Failure catch (f) {
      if (context.mounted) _erreur(context, f.message);
    }
  }
}

class _Chiffre extends StatelessWidget {
  const _Chiffre({required this.libelle, required this.valeur, required this.couleur});
  final String libelle;
  final int valeur;
  final Color couleur;

  @override
  Widget build(BuildContext context) => _Carte(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(libelle, style: TextStyle(color: Neon.gris, fontSize: 12)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(Fcfa.formater(valeur),
                  style: TextStyle(color: couleur, fontSize: 20, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
}

void _erreur(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), backgroundColor: Neon.crimson),
  );
}

class _Carte extends StatelessWidget {
  const _Carte({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Neon.carteHaute,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Neon.bordure),
        ),
        child: child,
      );
}

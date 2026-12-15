import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/printing/imprimante_config.dart';
import '../../../../core/printing/ticket_printer.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/commande.dart';
import '../controllers/prise_commande_providers.dart';
import '../controllers/suggestion_providers.dart';

/// Étape 3 du tunnel de validation, après le choix du type
/// ([choisirTypeCommande]) : type rappelé en haut, récapitulatif, total, puis
/// « Envoyer en cuisine ». Pas de numéro de table.
/// Brochettier : vente directe — mode de paiement puis « Encaisser la vente ».
/// Se ferme en renvoyant la [CommandeCreee] en cas de succès.
class ValidationCommandeSheet extends ConsumerStatefulWidget {
  const ValidationCommandeSheet({super.key});

  @override
  ConsumerState<ValidationCommandeSheet> createState() => _ValidationCommandeSheetState();
}

class _ValidationCommandeSheetState extends ConsumerState<ValidationCommandeSheet> {
  bool _envoi = false;
  String? _erreur;

  /// Vente directe du brochettier : mode de paiement reçu (espèces par défaut).
  ModePaiement _mode = ModePaiement.espece;

  /// Vente directe : brochettier ou panier sans préparation.
  bool get _venteDirecte {
    final s = ref.read(sessionControllerProvider).valueOrNull;
    if (s is! EmployeConnecte) return false;
    return s.employe.role == RoleEmploye.brochettier ||
        ref.read(panierProvider).venteDirecte;
  }

  Future<void> _envoyer() async {
    final messager = ScaffoldMessenger.of(context);
    final session = ref.read(sessionControllerProvider.notifier);
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      final estVenteDirecte = _venteDirecte;
      final panierAvant = ref.read(panierProvider);
      final modeAvant = _mode;
      final creee = await ref.read(panierProvider.notifier).envoyer(
          modePaiement: estVenteDirecte ? modeAvant : null);
      HapticFeedback.mediumImpact();
      // Enregistre les attributions de suggestion ; pour les ventes directes
      // (brochettier, bar, caisse), crédite immédiatement le wallet.
      final actions = ref.read(actionsSuggestionProvider);
      await actions.enregistrerApresCommande(creee.id, panier: panierAvant);
      if (estVenteDirecte) await actions.crediterEtRafraichir(creee.id);
      if (mounted) Navigator.pop(context, creee);
      if (estVenteDirecte && ref.read(autoImpressionProvider)) {
        final etat = ref.read(sessionControllerProvider).valueOrNull;
        final nom = etat is EmployeConnecte ? etat.restaurant.nom : 'BIK Resto';
        TicketPrinter.imprimerTicketCaisseManager(
          imprimante: ref.read(imprimanteProvider),
          nomEtablissement: nom,
          numeroCommande: '${creee.numero ?? ''}',
          lignes: [
            for (final l in panierAvant.lignes)
              (produit: l.produit.nom, quantite: l.quantite, prixUnitaire: l.produit.prix),
          ],
          total: panierAvant.total,
          modePaiement: modeAvant.code,
          date: DateTime.now(),
        ).ignore();
      }
    } on SessionExpireeFailure catch (f) {
      if (mounted) Navigator.pop(context);
      messager.showSnackBar(SnackBar(content: Text(f.message)));
      await session.deconnecter();
    } on Failure catch (f) {
      HapticFeedback.heavyImpact();
      if (f is MetierFailure) ref.invalidate(produitsProvider);
      if (mounted) setState(() => _erreur = f.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final panier = ref.watch(panierProvider);
    ref.watch(sessionControllerProvider);
    final directe = _venteDirecte;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Résumé de la commande', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),

              // Type choisi à l'étape précédente, rappelé en haut
              DecoratedBox(
                key: const ValueKey('rappel-type'),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Text(
                    panier.type == TypeCommande.surPlace ? '🍽️  Sur place' : '🛍️  À emporter',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),

              // Récapitulatif
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 8),
              for (final l in panier.lignes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 36,
                        child: Text('${l.quantite}×', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Expanded(child: Text(l.produit.nom)),
                      Text(Fcfa.formater(l.sousTotal)),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('Total à payer', style: theme.textTheme.titleMedium),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        Fcfa.formater(panier.total),
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),

              // Vente directe (brochettier) : encaissée immédiatement
              if (directe) ...[
                const SizedBox(height: 16),
                Text('Paiement reçu', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SegmentedButton<ModePaiement>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                        value: ModePaiement.espece, icon: Icon(Icons.payments_outlined), label: Text('Espèces')),
                    ButtonSegment(
                        value: ModePaiement.mobileMoney,
                        icon: Icon(Icons.phone_android),
                        label: Text('Mobile Money')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => setState(() => _mode = s.first),
                ),
                const SizedBox(height: 8),
                Text(
                  'Vente directe au comptoir : enregistrée payée tout de suite, sans passage en préparation.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],

              if (_erreur != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(Icons.error, color: theme.colorScheme.error),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_erreur!, style: TextStyle(color: theme.colorScheme.error))),
                  ],
                ),
              ],

              // Envoi
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                onPressed: panier.estVide || _envoi ? null : _envoyer,
                icon: _envoi
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Icon(directe ? Icons.point_of_sale : Icons.send),
                label: Text(directe ? 'Encaisser la vente' : 'Envoyer en cuisine'),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: _envoi ? null : () => Navigator.pop(context),
                child: const Text('Modifier le panier'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

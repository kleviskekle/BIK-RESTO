import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/printing/imprimante_config.dart';
import '../../../../core/printing/ticket_printer.dart';
import '../../../../core/utils/durees.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/manager_entities.dart';
import '../controllers/manager_providers.dart';

final _heure = DateFormat('HH:mm');

String _contexte(CommandeManager c) {
  final table = c.numTable?.trim() ?? '';
  return [
    c.type == TypeCommande.surPlace ? (table.isEmpty ? 'Sur place' : 'Table $table') : 'À emporter',
    if (c.serveuse != null) c.serveuse!,
  ].join(' · ');
}

/// Liste des commandes avec filtres ; un clic ouvre le détail et les actions.
class VueCommandes extends ConsumerWidget {
  const VueCommandes({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commandes = ref.watch(commandesManagerProvider);
    final filtre = ref.watch(filtreCommandesProvider);

    return commandes.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (liste) {
        final visibles = liste.where((c) => c.correspond(filtre)).toList();
        return Column(
          children: [
            SizedBox(
              height: 56,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                children: [
                  for (final f in FiltreCommandes.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        showCheckmark: false,
                        label: Text('${f.libelle} (${liste.where((c) => c.correspond(f)).length})'),
                        selected: f == filtre,
                        onSelected: (_) => ref.read(filtreCommandesProvider.notifier).state = f,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => ref.refresh(commandesManagerProvider.future),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  children: [
                    _BandeauSynthese(filtre: filtre, commandes: visibles),
                    const SizedBox(height: 10),
                    if (visibles.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Text('Aucune commande.', textAlign: TextAlign.center),
                      )
                    else
                      for (final c in visibles) ...[
                        switch (filtre) {
                          FiltreCommandes.aEncaisser => _CarteAEncaisser(c),
                          FiltreCommandes.enCuisine => _CarteEnCuisine(c),
                          FiltreCommandes.encaissees => _CarteEncaissee(c),
                          _ => _LigneCommande(c),
                        },
                        const SizedBox(height: 8),
                      ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Synthèse financière de l'onglet
// ---------------------------------------------------------------------------

class _BandeauSynthese extends StatelessWidget {
  const _BandeauSynthese({required this.filtre, required this.commandes});

  final FiltreCommandes filtre;
  final List<CommandeManager> commandes;

  @override
  Widget build(BuildContext context) {
    final total = commandes.fold<int>(0, (s, c) => s + c.total);
    final n = commandes.length;
    final (libelle, couleur, icone) = switch (filtre) {
      FiltreCommandes.aEncaisser => ('Total restant à encaisser', Neon.ambre, Icons.hourglass_bottom),
      FiltreCommandes.enCuisine => ('Valeur en cuisine', Neon.cyan, Icons.soup_kitchen_outlined),
      FiltreCommandes.encaissees => ("Total encaissé aujourd'hui", Neon.emeraude, Icons.check_circle_outline),
      FiltreCommandes.annulees => ('Total annulé', Neon.crimson, Icons.block),
      FiltreCommandes.toutes => ('Total des commandes', Neon.gris, Icons.receipt_long_outlined),
    };
    return Container(
      key: const ValueKey('synthese-commandes'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Color.alphaBlend(couleur.withValues(alpha: 0.08), Neon.carte),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: couleur.withValues(alpha: 0.45)),
        boxShadow: [BoxShadow(color: couleur.withValues(alpha: 0.10), blurRadius: 16, spreadRadius: -6)],
      ),
      child: Row(
        children: [
          Icon(icone, color: couleur),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(libelle, style: const TextStyle(fontSize: 12, letterSpacing: 0.4, color: Neon.gris)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Fcfa.formater(total),
                    style: Neon.chiffres.copyWith(fontSize: 24, fontWeight: FontWeight.w700, color: couleur),
                  ),
                ),
              ],
            ),
          ),
          Text(
            '$n commande${n > 1 ? 's' : ''}',
            style: Neon.chiffres.copyWith(fontSize: 13, color: Neon.texte),
          ),
        ],
      ),
    );
  }
}

/// Articles : un par ligne (« 2× Burger classique »).
class _Articles extends StatelessWidget {
  const _Articles(this.c, {this.grand = false});

  final CommandeManager c;
  final bool grand;

  @override
  Widget build(BuildContext context) {
    if (c.lignes.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final l in c.lignes)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '${l.quantite}× ${l.produit}',
              style: TextStyle(fontSize: grand ? 15 : 13.5, color: Neon.texte, height: 1.3),
            ),
          ),
      ],
    );
  }
}

Widget _numero(CommandeManager c, Color couleur) => Container(
      constraints: const BoxConstraints(minWidth: 46),
      height: 46,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        c.numero == null ? '–' : '#${c.numero}',
        style: Neon.chiffres.copyWith(fontSize: 15, fontWeight: FontWeight.w800, color: Neon.texte),
      ),
    );

Widget _pilule(String texte, Color couleur, {IconData? icone}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: couleur.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icone != null) ...[Icon(icone, size: 13, color: couleur), const SizedBox(width: 4)],
          Text(texte, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: couleur)),
        ],
      ),
    );

void _ouvrirDetail(BuildContext context, CommandeManager c) =>
    showDialog<void>(context: context, builder: (_) => DetailCommande(commandeId: c.id));

// ---------------------------------------------------------------------------
// « À encaisser » : caisse et paiement
// ---------------------------------------------------------------------------

class _CarteAEncaisser extends StatelessWidget {
  const _CarteAEncaisser(this.c);

  final CommandeManager c;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Neon.ambre.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _ouvrirDetail(context, c),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _numero(c, Neon.ambre),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_contexte(c), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    _Articles(c),
                    const SizedBox(height: 4),
                    Text('${_heure.format(c.creeLe)} · ${c.statut.libelle}',
                        style: const TextStyle(fontSize: 12, color: Neon.gris)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    Fcfa.formater(c.total),
                    style: Neon.chiffres.copyWith(fontSize: 16, fontWeight: FontWeight.w800, color: Neon.texte),
                  ),
                  const SizedBox(height: 6),
                  _pilule('À encaisser', Neon.ambre, icone: Icons.schedule),
                  // Encaissement : par le vendeur qui perçoit les fonds (pas ici).
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// « En cuisine » : suivi de production + action rapide de retrait
// ---------------------------------------------------------------------------

class _CarteEnCuisine extends ConsumerStatefulWidget {
  const _CarteEnCuisine(this.c);

  final CommandeManager c;

  @override
  ConsumerState<_CarteEnCuisine> createState() => _CarteEnCuisineState();
}

class _CarteEnCuisineState extends ConsumerState<_CarteEnCuisine> {
  bool _enCours = false;

  Future<void> _marquerRetire() async {
    setState(() => _enCours = true);
    try {
      await ref.read(cuisineRepositoryProvider).marquerServie(widget.c.id);
      ref.invalidate(commandesManagerProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur : $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final minutes = DateTime.now().difference(c.creeLe).inMinutes.clamp(0, 999);
    final (texte, couleur, icone) = switch (c.statut) {
      StatutCommande.enCuisine => ('En préparation', const Color(0xFFEAB308), Icons.local_fire_department),
      StatutCommande.prete => ('Prête · à servir', Neon.emeraude, Icons.room_service),
      _ => ('Envoyée', const Color(0xFF3B82F6), Icons.send),
    };
    final couleurAttente = minutes >= 20
        ? Neon.crimson
        : minutes >= 10
            ? Neon.ambre
            : Neon.gris;

    // Temps écoulé depuis le passage à "Prête" (attente de retrait physique).
    final prete = c.statut == StatutCommande.prete;
    final minutesPrete = prete && c.preteLe != null
        ? DateTime.now().difference(c.preteLe!).inMinutes.clamp(0, 999)
        : null;
    final couleurPrete = minutesPrete == null
        ? Neon.emeraude
        : minutesPrete >= 4
            ? Neon.crimson
            : minutesPrete >= 2
                ? Neon.ambre
                : Neon.emeraude;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: couleur.withValues(alpha: prete ? 0.75 : 0.45), width: prete ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _ouvrirDetail(context, c),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _numero(c, couleur),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _contexte(c),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _pilule(texte, couleur, icone: icone),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.timer_outlined, size: 18, color: couleurAttente),
                  const SizedBox(width: 4),
                  Text(
                    '$minutes min',
                    key: ValueKey('attente-${c.id}'),
                    style: Neon.chiffres.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: couleurAttente),
                  ),
                  const SizedBox(width: 6),
                  Text("d'attente · envoyée à ${_heure.format(c.creeLe)}",
                      style: const TextStyle(fontSize: 12, color: Neon.gris)),
                ],
              ),
              // Bandeau "Prête depuis X min" affiché dès que le plat est prêt.
              if (prete) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: couleurPrete.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: couleurPrete.withValues(alpha: 0.55)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.room_service, size: 16, color: couleurPrete),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          minutesPrete == null
                              ? 'Prête · En attente de retrait'
                              : 'Prête depuis $minutesPrete min · À retirer',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: couleurPrete,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const Divider(height: 18),
              _Articles(c, grand: true),
              const SizedBox(height: 8),
              if (prete)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    backgroundColor: Neon.emeraude,
                    foregroundColor: Colors.black,
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  onPressed: _enCours ? null : _marquerRetire,
                  icon: _enCours
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Icon(Icons.check_circle_outline, size: 20),
                  label: const Text('Marquer retiré'),
                )
              else
                const Text(
                  "Suivi uniquement : la cuisson se pilote depuis les écrans de préparation.",
                  style: TextStyle(fontSize: 11, color: Neon.gris),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// « Encaissées » : historique et audit
// ---------------------------------------------------------------------------

class _CarteEncaissee extends ConsumerWidget {
  const _CarteEncaissee(this.c);

  final CommandeManager c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = c.modePaiement;
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final peutAnnuler = session is EmployeConnecte &&
        (session.employe.role == RoleEmploye.admin ||
            session.employe.role == RoleEmploye.manager);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Neon.carte.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Neon.emeraude.withValues(alpha: 0.28)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _ouvrirDetail(context, c),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _numero(c, Neon.emeraude),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_contexte(c), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      _Articles(c),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(mode == ModePaiement.mobileMoney ? Icons.phone_android : Icons.payments_outlined,
                              size: 14, color: Neon.emeraude),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '${mode?.libelle ?? 'Encaissée'}'
                              '${c.encaisseLe == null ? '' : ' · encaissée à ${_heure.format(c.encaisseLe!)}'}',
                              style: const TextStyle(fontSize: 12, color: Neon.gris),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // Bouton annulation (manager/admin uniquement)
                    if (peutAnnuler)
                      SizedBox(
                        width: 32,
                        height: 32,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          tooltip: 'Annuler la commande',
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          color: Theme.of(context).colorScheme.error.withValues(alpha: 0.7),
                          onPressed: () async {
                            final annulee = await showDialog<bool>(
                              context: context,
                              builder: (_) => _DialogueAnnulation(commande: c),
                            );
                            if (annulee == true) {
                              ref.invalidate(commandesManagerProvider);
                            }
                          },
                        ),
                      )
                    else
                      const SizedBox(height: 32),
                    const SizedBox(height: 4),
                    Text(
                      Fcfa.formater(c.total),
                      style: Neon.chiffres.copyWith(fontSize: 16, fontWeight: FontWeight.w700, color: Neon.texte),
                    ),
                    const SizedBox(height: 6),
                    _pilule('Payée', Neon.emeraude, icone: Icons.check),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LigneCommande extends StatelessWidget {
  const _LigneCommande(this.commande);

  final CommandeManager commande;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = commande;
    final n = c.lignes.fold<int>(0, (s, l) => s + l.quantite);

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: () => showDialog<void>(context: context, builder: (_) => DetailCommande(commandeId: c.id)),
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.secondaryContainer,
          child: Text(c.numero == null ? '–' : '${c.numero}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        title: Text(_contexte(c)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Articles commandés : « 1× Burger Spécial · 2× Coca-Cola »
            if (c.lignes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 2),
                child: Text(
                  c.lignes.map((l) => '${l.quantite}× ${l.produit}').join(' · '),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.colorScheme.onSurface, height: 1.35),
                ),
              ),
            Text(
              '${c.lignes.isEmpty ? '$n article${n > 1 ? 's' : ''} · ' : ''}'
              '${_heure.format(c.creeLe)} · ${c.statut.libelle}',
            ),
          ],
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              Fcfa.formater(c.total),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                decoration: c.annulee ? TextDecoration.lineThrough : null,
              ),
            ),
            _Etat(c),
          ],
        ),
      ),
    );
  }
}

/// État de paiement : icône + libellé (jamais la couleur seule).
class _Etat extends StatelessWidget {
  const _Etat(this.c);

  final CommandeManager c;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icone, texte, couleur) = c.annulee
        ? (Icons.block, 'Annulée', theme.colorScheme.error)
        : c.encaissee
            ? (Icons.check_circle, c.modePaiement?.libelle ?? 'Encaissée', Neon.emeraude)
            : (Icons.schedule, 'À encaisser', Neon.ambre);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, size: 14, color: couleur),
        const SizedBox(width: 4),
        Text(texte, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// Détail d'une commande, strictement informatif : numéro, type, émetteur,
/// statut, articles (prix unitaires, sous-totaux), total, routage.
/// Aucun encaissement ni modification ici (les vendeurs encaissent) ;
/// l'annulation (motif obligatoire) est réservée à l'admin.
/// Relit la commande dans le provider : l'affichage suit le temps réel.
class DetailCommande extends ConsumerWidget {
  const DetailCommande({super.key, required this.commandeId});

  final String commandeId;

  static String _role(String? role) => switch (role) {
        null => '',
        final r => ' (${RoleEmploye.depuisBase(r).libelle})',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final liste = ref.watch(commandesManagerProvider).valueOrNull ?? const [];
    final c = liste.where((x) => x.id == commandeId).firstOrNull;
    if (c == null) {
      return AlertDialog(
        content: const Text('Commande introuvable.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer'))],
      );
    }
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final peutAnnuler = session is EmployeConnecte &&
        (session.employe.role == RoleEmploye.admin ||
            session.employe.role == RoleEmploye.manager);

    final (paiement, couleurPaiement) = c.annulee
        ? ('Annulée', Neon.crimson)
        : c.encaissee
            ? ('Encaissée${c.modePaiement == null ? '' : ' · ${c.modePaiement!.libelle}'}'
                  '${c.encaisseLe == null ? '' : ' à ${_heure.format(c.encaisseLe!)}'}', Neon.emeraude)
            : ('À encaisser', Neon.ambre);

    // Routage : articles regroupés par écran de destination
    final routage = <String, List<String>>{};
    for (final l in c.lignes) {
      routage.putIfAbsent(l.routage, () => []).add(l.produit);
    }

    Widget info(IconData icone, String libelle, String valeur, {Color? couleur}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Icon(icone, size: 16, color: Neon.gris),
              const SizedBox(width: 8),
              SizedBox(width: 96, child: Text(libelle, style: const TextStyle(fontSize: 13, color: Neon.gris))),
              Expanded(
                child: Text(valeur,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: couleur ?? Neon.texte)),
              ),
            ],
          ),
        );

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text('Commande n°${c.numero ?? '–'}', style: theme.textTheme.headlineSmall),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Fermer',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              info(Icons.restaurant_outlined, 'Type', c.type == TypeCommande.surPlace ? 'Sur place' : 'À emporter'),
              info(Icons.person_outline, 'Émetteur', '${c.serveuse ?? 'Inconnu'}${_role(c.emetteurRole)}'),
              info(Icons.schedule, 'Passée à', _heure.format(c.creeLe)),
              info(Icons.local_fire_department_outlined, 'Statut', c.statut.libelle),
              info(Icons.payments_outlined, 'Paiement', paiement, couleur: couleurPaiement),
              if (c.preteLe != null)
                info(
                  Icons.room_service_outlined,
                  'Service',
                  'Prête à ${_heure.format(c.preteLe!)}'
                      '${c.recupereeLe == null ? ' · pas encore récupérée' : ' · récupérée à ${_heure.format(c.recupereeLe!)} (${Durees.court(c.delaiRecuperation!)})'}',
                ),
              if (c.annulee) info(Icons.block, 'Motif', c.motifAnnulation ?? '—', couleur: Neon.crimson),
              const Divider(height: 24),
              // Articles : quantité, prix unitaire, sous-total, destination
              for (final l in c.lignes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 36,
                        child: Text('${l.quantite}×', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.produit, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(
                              "${Fcfa.formater(l.prixUnitaire)} l'unité · ➔ ${l.routage}",
                              style: const TextStyle(fontSize: 12, color: Neon.gris),
                            ),
                          ],
                        ),
                      ),
                      Text(Fcfa.formater(l.sousTotal), style: Neon.chiffres.copyWith(fontSize: 14)),
                    ],
                  ),
                ),
              const Divider(height: 24),
              Row(
                children: [
                  Text('Total', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Text(
                    Fcfa.formater(c.total),
                    key: const ValueKey('total-detail-commande'),
                    style: Neon.chiffres.copyWith(fontSize: 24, fontWeight: FontWeight.w800, color: Neon.texte),
                  ),
                ],
              ),
              if (routage.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Neon.carteHaute,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Neon.bordure),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Routage', style: TextStyle(fontSize: 12, letterSpacing: 0.5, color: Neon.gris)),
                      const SizedBox(height: 6),
                      for (final e in routage.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text('${e.value.join(', ')}  ➔  ${e.key}', style: const TextStyle(fontSize: 13)),
                        ),
                    ],
                  ),
                ),
              ],
              // ── Bouton Réimprimer ──────────────────────────────────────
              const SizedBox(height: 16),
              _BoutonReimprimer(c),
              // Annulation : manager ou admin, motif obligatoire, y compris encaissées
              if (peutAnnuler && !c.annulee) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                    onPressed: () async {
                      final annulee = await showDialog<bool>(
                        context: context,
                        builder: (_) => _DialogueAnnulation(commande: c),
                      );
                      if (annulee == true && context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.block),
                    label: const Text('Annuler la commande'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── Bouton Réimprimer ─────────────────────────────────────────────────────────

class _BoutonReimprimer extends ConsumerStatefulWidget {
  const _BoutonReimprimer(this.commande);
  final CommandeManager commande;

  @override
  ConsumerState<_BoutonReimprimer> createState() => _BoutonReimprimerState();
}

class _BoutonReimprimerState extends ConsumerState<_BoutonReimprimer> {
  bool _envoi = false;

  String get _nomEtablissement {
    final s = ref.read(sessionControllerProvider).valueOrNull;
    return s is EmployeConnecte ? s.restaurant.nom : 'BIK Resto';
  }

  Future<void> _reimprimer() async {
    setState(() => _envoi = true);
    final c = widget.commande;
    final imprimante = ref.read(imprimanteProvider);
    try {
      final lignes = [
        for (final l in c.lignes)
          (produit: l.produit, quantite: l.quantite, prixUnitaire: l.prixUnitaire),
      ];
      await TicketPrinter.imprimerTicketCaisseManager(
        imprimante: imprimante,
        nomEtablissement: _nomEtablissement,
        numeroCommande: '${c.numero ?? ''}',
        lignes: lignes,
        total: c.total,
        modePaiement: c.modePaiement?.code ?? 'en_attente',
        date: c.encaisseLe ?? c.creeLe,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              imprimante == null
                  ? 'Dialogue d\'impression ouvert'
                  : 'Ticket envoyé à ${imprimante.name}',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impression échouée : $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: OutlinedButton.icon(
        onPressed: _envoi ? null : _reimprimer,
        icon: _envoi
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.print_outlined),
        label: const Text('Réimprimer'),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _DialogueAnnulation extends ConsumerStatefulWidget {
  const _DialogueAnnulation({required this.commande});

  final CommandeManager commande;

  @override
  ConsumerState<_DialogueAnnulation> createState() => _DialogueAnnulationState();
}

class _DialogueAnnulationState extends ConsumerState<_DialogueAnnulation> {
  final _motif = TextEditingController();
  bool _envoi = false;

  static const _motifsRapides = [
    'Erreur de saisie',
    'Client a changé d\'avis',
    'Erreur de doublon',
    'Client parti',
    'Produit indisponible',
  ];

  @override
  void dispose() {
    _motif.dispose();
    super.dispose();
  }

  Future<void> _valider() async {
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsManagerProvider).annuler(widget.commande, _motif.text),
      messageSucces: 'Commande n°${widget.commande.numero} annulée',
    );
    if (!mounted) return;
    setState(() => _envoi = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final valide = _motif.text.trim().length >= 3;
    return AlertDialog(
      title: Text('Annuler la commande n°${widget.commande.numero ?? '–'} ?'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Les articles suivis en stock y seront remis.'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final m in _motifsRapides)
                  ActionChip(
                    label: Text(m),
                    onPressed: () => setState(() => _motif.text = m),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _motif,
              autofocus: true,
              maxLength: 200,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Motif (obligatoire)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Retour')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
          onPressed: valide && !_envoi ? _valider : null,
          child: const Text('Annuler la commande'),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/printing/imprimante_config.dart';
import '../../../../core/printing/ticket_printer.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/remise_caisse_statut.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/commande.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';
import '../controllers/prise_commande_providers.dart';

/// Suivi des commandes récentes de la serveuse (fenêtre 48h par défaut).
class MesCommandesVue extends ConsumerWidget {
  const MesCommandesVue({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commandes = ref.watch(mesCommandesProvider);
    final fenetre = ref.watch(fenetreCommandesProvider);

    Widget messageVide() => ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(fenetre.messagevide, textAlign: TextAlign.center),
            ),
          ],
        );

    return RefreshIndicator(
      onRefresh: () => ref.refresh(mesCommandesProvider.future),
      child: Column(
        children: [
          // ── Sélecteur de période ──────────────────────────────────────────
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                for (final f in FenetreCommandes.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      showCheckmark: false,
                      label: Text(f.libelle),
                      selected: fenetre == f,
                      onSelected: (_) =>
                          ref.read(fenetreCommandesProvider.notifier).state = f,
                    ),
                  ),
              ],
            ),
          ),
          // ── Liste des commandes ───────────────────────────────────────────
          Expanded(
            child: commandes.when(
              skipLoadingOnReload: true,
              skipLoadingOnRefresh: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ListView(children: [
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text('$e\nTirez vers le bas pour réessayer.',
                      textAlign: TextAlign.center),
                ),
              ]),
              data: (liste) => liste.isEmpty
                  ? messageVide()
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: liste.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => _CarteCommande(liste[i]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CarteCommande extends StatelessWidget {
  const _CarteCommande(this.commande);

  final CommandeResume commande;

  static final _heure = DateFormat('HH:mm');

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final c = commande;
    final table = c.numTable?.trim() ?? '';
    final titre =
        c.type == TypeCommande.surPlace ? 'Sur place${table.isEmpty ? '' : ' · Table $table'}' : 'À emporter';
    final secondaire = TextStyle(fontSize: 13, color: couleurs.onSurfaceVariant);

    // Ligne secondaire aérée : « 1 article • 03:40 • Espèces » (ou « À encaisser »).
    final infos = <Widget>[
      // Détail des articles affiché ci-dessus ; le nombre seul en secours.
      if (c.lignes.isEmpty) Text('${c.nbArticles} article${c.nbArticles > 1 ? 's' : ''}', style: secondaire),
      Text(_heure.format(c.creeLe), style: secondaire),
      // Paiement : encaissée (mode) ; sur place servie -> à encaisser ;
      // à emporter -> payée au retrait ; sur place en cuisine -> payée à table.
      if (!c.annulee)
        c.encaissee
            ? Text(c.modePaiement?.libelle ?? 'Encaissée', style: secondaire)
            : c.argentARecuperer
                ? const Text(
                    'À encaisser',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFFC2410C)),
                  )
                : Text(c.type == TypeCommande.surPlace ? 'Paiement à table' : 'Paiement au retrait',
                    style: secondaire),
    ];

    final contenu = Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            // Badge d'identifiant « #29 »
            Container(
              constraints: const BoxConstraints(minWidth: 48),
              height: 48,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(color: couleurs.secondaryContainer, borderRadius: BorderRadius.circular(12)),
              child: Text(
                c.numero == null ? '–' : '#${c.numero}',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: couleurs.onSurface),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: couleurs.onSurface),
                  ),
                  if (c.lignes.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    // Articles commandés : « 1× Burger Spécial · 2× Coca-Cola »
                    Text(
                      c.lignes.map((l) => '${l.$1}× ${l.$2}').join(' · '),
                      key: ValueKey('articles-${c.id}'),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, height: 1.35, color: couleurs.onSurface),
                    ),
                  ],
                  const SizedBox(height: 4),
                  // Le « • » accompagne l'élément qui le suit (jamais seul en fin de ligne).
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (var i = 0; i < infos.length; i++)
                        i == 0
                            ? infos[i]
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [Text('  •  ', style: secondaire), Flexible(child: infos[i])],
                              ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _PuceStatut(c.statut),
                const SizedBox(height: 6),
                Text(
                  Fcfa.formater(c.total),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: couleurs.onSurface),
                ),
              ],
            ),
          ],
        ),
      );
    final montrerEncaisser = c.argentARecuperer;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: couleurs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: montrerEncaisser ? const Color(0xFFFED7AA) : couleurs.outlineVariant,
        ),
        boxShadow: AppTheme.ombreCarte,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          contenu,
          if (montrerEncaisser)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Align(alignment: Alignment.centerRight, child: _BoutonEncaisser(c)),
            ),
          if (c.encaissee && !c.annulee)
            _BandeauRemiseCaisse(c),
        ],
      ),
    );
  }
}

class _BoutonEncaisser extends ConsumerWidget {
  const _BoutonEncaisser(this.c);

  final CommandeResume c;

  Future<void> _encaisser(BuildContext context, WidgetRef ref) async {
    final mode = await showModalBottomSheet<ModePaiement>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Récupérer l’argent · commande #${c.numero ?? '–'}', style: Theme.of(context).textTheme.titleLarge),
              Text(Fcfa.formater(c.total),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              for (final m in ModePaiement.proposes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FilledButton.tonalIcon(
                    key: ValueKey('encaisser-mes-${m.code}'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    onPressed: () => Navigator.pop(context, m),
                    icon: Icon(m == ModePaiement.espece ? Icons.payments_outlined : Icons.phone_android),
                    label: Text(m.libelle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (mode == null || !context.mounted) return;
    final messager = ScaffoldMessenger.of(context);
    try {
      await ref.read(commandeRepositoryProvider).encaisserCommande(c.id, mode);
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('💰 Commande #${c.numero ?? '–'} encaissée (${mode.libelle}) · ${Fcfa.formater(c.total)}'),
        ));
      if (ref.read(autoImpressionProvider) && c.lignes.isNotEmpty) {
        final etat = ref.read(sessionControllerProvider).valueOrNull;
        final nom = etat is EmployeConnecte ? etat.restaurant.nom : 'BIK Resto';
        TicketPrinter.imprimerTicketCaisseManager(
          imprimante: ref.read(imprimanteProvider),
          nomEtablissement: nom,
          numeroCommande: '${c.numero ?? ''}',
          lignes: [for (final l in c.lignes) (produit: l.$2, quantite: l.$1, prixUnitaire: 0)],
          total: c.total,
          modePaiement: mode.code,
          date: DateTime.now(),
        ).ignore();
      }
    } on Failure catch (f) {
      messager.showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      ref.invalidate(mesCommandesProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FilledButton.tonalIcon(
      key: ValueKey('encaisser-${c.id}'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      onPressed: () => _encaisser(context, ref),
      icon: const Icon(Icons.payments_outlined, size: 16),
      label: const Text('Récupérer l’argent 💰'),
    );
  }
}

/// Bandeau en bas d'une commande encaissée : gère les états de remise à la caisse.
class _BandeauRemiseCaisse extends ConsumerStatefulWidget {
  const _BandeauRemiseCaisse(this.c);
  final CommandeResume c;

  @override
  ConsumerState<_BandeauRemiseCaisse> createState() => _BandeauRemiseCaisseState();
}

class _BandeauRemiseCaisseState extends ConsumerState<_BandeauRemiseCaisse> {
  bool _chargement = false;

  Future<void> _envoyer() async {
    if (_chargement) return;
    setState(() => _chargement = true);
    final messager = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(commandeRepositoryProvider)
          .demanderRemiseCaisse(widget.c.id, widget.c.total);
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(
            '💸 Commande #${widget.c.numero ?? '–'} · ${Fcfa.formater(widget.c.total)} envoyée à la caisse',
          ),
          backgroundColor: const Color(0xFF7C3AED),
        ));
    } on Failure catch (f) {
      messager.showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      if (mounted) {
        setState(() => _chargement = false);
        ref.invalidate(mesCommandesProvider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final statut = c.remiseCaisseStatut;

    Widget contenu;

    if (statut == RemiseCaisseStatut.enAttente) {
      contenu = const Row(
        children: [
          Icon(Icons.hourglass_top, size: 14, color: Color(0xFFD97706)),
          SizedBox(width: 6),
          Text(
            'En attente de réception',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFFD97706)),
          ),
        ],
      );
    } else if (statut == RemiseCaisseStatut.validee) {
      contenu = const Row(
        children: [
          Icon(Icons.check_circle_outline, size: 14, color: Color(0xFF047857)),
          SizedBox(width: 6),
          Text(
            'Argent reçu par la caisse',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF047857)),
          ),
        ],
      );
    } else {
      // null = pas encore envoyé, refusee = à renvoyer
      final estRefus = statut == RemiseCaisseStatut.refusee;
      contenu = Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (estRefus)
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cancel_outlined, size: 14, color: Color(0xFFB91C1C)),
                SizedBox(width: 4),
                Text(
                  'Remise refusée',
                  style: TextStyle(fontSize: 12, color: Color(0xFFB91C1C), fontWeight: FontWeight.w600),
                ),
              ],
            )
          else
            const SizedBox.shrink(),
          if (_chargement)
            const SizedBox(
              height: 36,
              width: 36,
              child: Padding(
                padding: EdgeInsets.all(8),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            FilledButton.tonalIcon(
              key: ValueKey('envoi-caisse-${c.id}'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              onPressed: _envoyer,
              icon: const Icon(Icons.savings_outlined, size: 16),
              label: Text(estRefus ? 'Renvoyer à la caisse' : 'Envoi à la caisse'),
            ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: contenu,
    );
  }
}

/// Statut en pilule moderne : fond clair, texte soutenu, bordure fine.
class _PuceStatut extends StatelessWidget {
  const _PuceStatut(this.statut);

  final StatutCommande statut;

  @override
  Widget build(BuildContext context) {
    final (fond, texte, bord) = switch (statut) {
      // Envoyée : bleu
      StatutCommande.enAttente => (const Color(0xFFEFF6FF), const Color(0xFF1D4ED8), const Color(0xFFBFDBFE)),
      // En préparation : orange
      StatutCommande.enCuisine => (const Color(0xFFFFF7ED), const Color(0xFFC2410C), const Color(0xFFFED7AA)),
      // Prête (à récupérer) : violet, distinct de « payée »
      StatutCommande.prete => (const Color(0xFFF5F3FF), const Color(0xFF6D28D9), const Color(0xFFDDD6FE)),
      // Terminée / payée : vert émeraude
      StatutCommande.recuperee || StatutCommande.servie || StatutCommande.payee => (
          const Color(0xFFECFDF5),
          const Color(0xFF047857),
          const Color(0xFFA7F3D0)
        ),
      StatutCommande.annulee => (const Color(0xFFFEF2F2), const Color(0xFFB91C1C), const Color(0xFFFECACA)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: bord),
      ),
      child: Text(
        statut.libelle,
        style: TextStyle(color: texte, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

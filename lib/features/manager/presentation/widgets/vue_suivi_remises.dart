import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/suivi_remises.dart';
import '../controllers/manager_providers.dart';
import '../controllers/suivi_remises_providers.dart';
import 'vue_remises_caisse.dart';

final _heure = DateFormat('HH:mm', 'fr');
final _jourCourt = DateFormat('dd/MM HH:mm', 'fr');
final _jourLong = DateFormat('EEEE d MMMM', 'fr');

// ═════════════════════════════════════════════════════════════════════════════
// Section « Remises caisse » : onglet « Ce soir » (argent attendu par serveuse)
// et onglet « Historique » (liste des remises, écran existant).
// ═════════════════════════════════════════════════════════════════════════════

class VueRemisesCaisseOnglets extends StatelessWidget {
  const VueRemisesCaisseOnglets({super.key});

  @override
  Widget build(BuildContext context) => const DefaultTabController(
        length: 2,
        child: Column(
          children: [
            TabBar(tabs: [Tab(text: 'Ce soir'), Tab(text: 'Historique')]),
            Expanded(child: TabBarView(children: [VueSuiviRemises(), VueRemisesCaisse()])),
          ],
        ),
      );
}

/// Pour chaque serveuse : argent encaissé, reçu par le manager, et ce qui
/// reste à remettre, commande par commande.
class VueSuiviRemises extends ConsumerWidget {
  const VueSuiviRemises({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Une commande change (temps réel) : on recharge le suivi.
    ref.listen(commandesManagerProvider, (avant, apres) {
      if (apres.hasValue && avant?.valueOrNull != apres.valueOrNull) {
        ref.invalidate(suiviRemisesProvider);
      }
    });
    final etat = ref.watch(suiviRemisesProvider);

    return RefreshIndicator(
      onRefresh: () => ref.refresh(suiviRemisesProvider.future),
      child: etat.when(
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [
          Padding(
            padding: const EdgeInsets.all(32),
            child: Column(children: [
              Text(e is Failure ? e.message : '$e', textAlign: TextAlign.center, style: TextStyle(color: Neon.gris)),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => ref.invalidate(suiviRemisesProvider), child: const Text('Réessayer')),
            ]),
          ),
        ]),
        data: (s) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _ChoixJour(jour: s.jour),
            const SizedBox(height: 8),
            _Resume(s),
            if (s.anciennes.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Anciennes(s.anciennes, total: s.totalAnciennes),
            ],
            const SizedBox(height: 12),
            if (s.serveuses.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'Aucune vente encaissée par une serveuse sur cette journée.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Neon.gris),
                ),
              )
            else
              for (final r in s.serveuses) ...[
                _CarteServeuse(r),
                const SizedBox(height: 10),
              ],
            if (s.nbVentesManager > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Ventes encaissées par le manager : ${s.nbVentesManager} commande(s), '
                  '${Fcfa.formater(s.totalVentesManager)}. Pas de remise à faire, il a déjà l\'argent.',
                  style: TextStyle(color: Neon.gris, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Choix de la journée ─────────────────────────────────────────────────────

class _ChoixJour extends ConsumerWidget {
  const _ChoixJour({required this.jour});

  final DateTime jour;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choisi = ref.watch(jourSuiviRemisesProvider);
    final enCours = choisi == null;
    void aller(int decalage) {
      final cible = DateTime(jour.year, jour.month, jour.day + decalage);
      final maintenant = DateTime.now().subtract(const Duration(hours: 6));
      final aujourdhui = DateTime(maintenant.year, maintenant.month, maintenant.day);
      ref.read(jourSuiviRemisesProvider.notifier).state = cible.isBefore(aujourdhui) ? cible : null;
    }

    final libelle = _jourLong.format(jour);
    return Row(
      children: [
        IconButton(
          tooltip: 'Journée précédente',
          onPressed: () => aller(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                enCours ? 'Ce soir' : '${libelle[0].toUpperCase()}${libelle.substring(1)}',
                style: TextStyle(color: Neon.texte, fontWeight: FontWeight.w700, fontSize: 15),
              ),
              Text(
                enCours ? 'Journée de service depuis 6 h' : 'De 6 h à 6 h le lendemain',
                style: TextStyle(color: Neon.gris, fontSize: 11),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Journée suivante',
          onPressed: enCours ? null : () => aller(1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

// ─── Résumé de la journée ────────────────────────────────────────────────────

class _Resume extends StatelessWidget {
  const _Resume(this.s);

  final SuiviRemises s;

  @override
  Widget build(BuildContext context) {
    final toutRecu = s.aRemettre == 0;
    final couleur = toutRecu ? Neon.emeraude : Neon.ambre;
    return _Cadre(
      bord: couleur.withValues(alpha: 0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(toutRecu ? Icons.check_circle : Icons.savings_outlined, color: couleur, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                toutRecu
                    ? (s.attendu == 0 ? 'Rien à remettre pour l\'instant' : 'Tout l\'argent des serveuses est reçu')
                    : 'Reste à récupérer : ${Fcfa.formater(s.aRemettre)}',
                style: TextStyle(color: couleur, fontWeight: FontWeight.w700, fontSize: 15),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _Chiffre('Attendu', s.attendu)),
            Expanded(child: _Chiffre('Reçu', s.recu)),
            Expanded(child: _Chiffre('À remettre', s.aRemettre, couleur: toutRecu ? null : Neon.ambre)),
          ]),
        ],
      ),
    );
  }
}

// ─── Jours précédents jamais remis ───────────────────────────────────────────

class _Anciennes extends StatelessWidget {
  const _Anciennes(this.commandes, {required this.total});

  final List<CommandeARemettre> commandes;
  final int total;

  @override
  Widget build(BuildContext context) => _Cadre(
        bord: Neon.crimson.withValues(alpha: 0.4),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            leading: const Icon(Icons.warning_amber, color: Neon.crimson),
            title: Text(
              'Jours précédents : ${commandes.length} commande(s) jamais reçue(s)',
              style: TextStyle(color: Neon.texte, fontWeight: FontWeight.w700, fontSize: 14),
            ),
            subtitle: Text(
              '${Fcfa.formater(total)} sur les 30 derniers jours',
              style: const TextStyle(color: Neon.crimson, fontSize: 12),
            ),
            children: [
              for (final c in commandes) _LigneCommande(c, avecNom: true, avecDate: true),
            ],
          ),
        ),
      );
}

// ─── Carte d'une serveuse ────────────────────────────────────────────────────

class _CarteServeuse extends StatelessWidget {
  const _CarteServeuse(this.r);

  final RemisesServeuse r;

  @override
  Widget build(BuildContext context) {
    final couleur = r.aJour ? Neon.emeraude : Neon.ambre;
    final details = [
      if (r.nbEnAttente > 0) '${r.nbEnAttente} en attente',
      if (r.nbNonEnvoyee > 0) '${r.nbNonEnvoyee} pas envoyée(s)',
      if (r.nbRefusee > 0) '${r.nbRefusee} refusée(s)',
    ];
    return _Cadre(
      bord: couleur.withValues(alpha: r.aJour ? 0.2 : 0.45),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          initiallyExpanded: !r.aJour,
          enabled: !r.aJour,
          showTrailingIcon: !r.aJour,
          title: Row(children: [
            Expanded(
              child: Text(r.nom, style: TextStyle(color: Neon.texte, fontWeight: FontWeight.w700, fontSize: 14)),
            ),
            Text(
              r.aJour ? 'Tout reçu' : 'Doit ${Fcfa.formater(r.aRemettre)}',
              style: TextStyle(color: couleur, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ]),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              [
                '${r.nb} commande(s)',
                'encaissé ${Fcfa.formater(r.total)}',
                'reçu ${Fcfa.formater(r.validee)}',
                ...details,
              ].join(' · '),
              style: TextStyle(color: Neon.gris, fontSize: 12),
            ),
          ),
          children: [for (final c in r.commandes) _LigneCommande(c)],
        ),
      ),
    );
  }
}

// ─── Ligne d'une commande à remettre ─────────────────────────────────────────

class _LigneCommande extends ConsumerStatefulWidget {
  const _LigneCommande(this.c, {this.avecNom = false, this.avecDate = false});

  final CommandeARemettre c;
  final bool avecNom;
  final bool avecDate;

  @override
  ConsumerState<_LigneCommande> createState() => _LigneCommandeState();
}

class _LigneCommandeState extends ConsumerState<_LigneCommande> {
  bool _envoi = false;

  Future<void> _agir(Future<void> Function() action) async {
    setState(() => _envoi = true);
    try {
      await action();
      ref.invalidate(suiviRemisesProvider);
      ref.invalidate(remisesCaisseProvider);
      ref.invalidate(commandesManagerProvider);
    } on Failure catch (f) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  Future<void> _recevoir() async {
    final c = widget.c;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Argent reçu ?'),
        content: Text(
          'Confirmer que tu as reçu ${Fcfa.formater(c.total)} de ${c.agentNom} '
          'pour la commande #${c.numero ?? '—'} ?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reçu')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _agir(() => ref.read(suiviRemisesRepositoryProvider).recevoir(c.commandeId));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final couleur = switch (c.etat) {
      EtatRemise.enAttente => Neon.ambre,
      EtatRemise.refusee || EtatRemise.nonEnvoyee => Neon.crimson,
      EtatRemise.validee => Neon.emeraude,
    };
    final quand = widget.avecDate ? _jourCourt.format(c.encaisseLe) : _heure.format(c.encaisseLe);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    '#${c.numero ?? '—'}',
                    if (widget.avecNom) c.agentNom,
                    Fcfa.formater(c.total),
                  ].join(' · '),
                  style: TextStyle(color: Neon.texte, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Text(
                  'Encaissée à $quand · ${c.etat.libelle}'
                  '${c.modePaiement != null && c.modePaiement != 'espece' ? ' · ${_libelleMode(c.modePaiement!)}' : ''}',
                  style: TextStyle(color: couleur, fontSize: 11),
                ),
              ],
            ),
          ),
          if (_envoi)
            const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
          else ...[
            if (c.etat == EtatRemise.enAttente)
              TextButton(
                onPressed: () => _agir(() => ref.read(suiviRemisesRepositoryProvider).refuser(c.commandeId)),
                style: TextButton.styleFrom(foregroundColor: Neon.crimson),
                child: const Text('Refuser'),
              ),
            const SizedBox(width: 4),
            FilledButton(
              onPressed: _recevoir,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF047857),
                foregroundColor: Colors.white,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Reçu'),
            ),
          ],
        ],
      ),
    );
  }
}

// ─── Petits éléments ─────────────────────────────────────────────────────────

class _Cadre extends StatelessWidget {
  const _Cadre({required this.child, required this.bord});

  final Widget child;
  final Color bord;

  @override
  Widget build(BuildContext context) => Material(
        color: Neon.carte,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: bord),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: child,
        ),
      );
}

class _Chiffre extends StatelessWidget {
  const _Chiffre(this.libelle, this.montant, {this.couleur});

  final String libelle;
  final int montant;
  final Color? couleur;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(libelle, style: TextStyle(color: Neon.gris, fontSize: 11)),
          Text(
            Fcfa.formater(montant),
            style: Neon.chiffres.copyWith(color: couleur ?? Neon.texte, fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
      );
}

String _libelleMode(String code) => switch (code) {
      'espece' => 'Espèces',
      'mobile_money' => 'Mobile Money',
      'carte' => 'Carte',
      _ => code,
    };

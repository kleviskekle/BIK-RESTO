import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../../equipe/presentation/section_primes.dart';
import '../../domain/entities/arrete_caisse.dart';
import '../controllers/manager_providers.dart';

final _date = DateFormat('dd/MM/yyyy HH:mm');

/// Écart d'espèces : juste (vert), manquant (rouge), surplus (ambre).
(String, Color, IconData) libelleEcart(int ecart) => ecart == 0
    ? ('Caisse juste', Neon.emeraude, Icons.check_circle)
    : ecart < 0
        ? ('Manquant ${Fcfa.formater(-ecart)}', Neon.crimson, Icons.warning_amber)
        : ('Surplus ${Fcfa.formater(ecart)}', Neon.ambre, Icons.info_outline);

/// Caisses & clôture (manager / admin) : arrêté de la période en cours
/// (encaissements par agent, comptage des espèces, écarts) + historique.
class VueCaisses extends ConsumerStatefulWidget {
  const VueCaisses({super.key});

  @override
  ConsumerState<VueCaisses> createState() => _VueCaissesState();
}

class _VueCaissesState extends ConsumerState<VueCaisses> {
  final _comptages = <String, TextEditingController>{};
  bool _envoi = false;

  @override
  void dispose() {
    for (final c in _comptages.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _champ(AgentCaisse a) =>
      _comptages.putIfAbsent(a.agentId ?? a.nom, () => TextEditingController()..addListener(() => setState(() {})));

  int? _reel(AgentCaisse a) => int.tryParse(_champ(a).text);

  Future<void> _cloturer(ArreteEnCours e) async {
    final reels = {for (final a in e.agents) a: _reel(a)};
    if (reels.values.any((r) => r == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saisissez les espèces remises par chaque agent avant de clôturer.')),
      );
      return;
    }
    final totalReel = reels.values.fold<int>(0, (s, r) => s + r!);
    final ecart = totalReel - e.totalEspeces;
    final (libelle, couleur, _) = libelleEcart(ecart);

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Valider et clôturer la journée ?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _LigneMontant('Total encaissé', e.totalEncaisse),
            _LigneMontant('Espèces attendues', e.totalEspeces),
            _LigneMontant('Espèces comptées', totalReel),
            const SizedBox(height: 6),
            Text(libelle, style: TextStyle(color: couleur, fontWeight: FontWeight.w700)),
            if (e.nbNonEncaissees > 0) ...[
              const SizedBox(height: 10),
              Text(
                '${e.nbNonEncaissees} commande(s) non encaissée(s) (${Fcfa.formater(e.montantNonEncaisse)}) '
                'seront reportées au service suivant.',
                style: const TextStyle(color: Neon.ambre),
              ),
            ],
            const SizedBox(height: 10),
            const Text(
              'Les encaissements de la période sont arrêtés et le tableau de bord repart à zéro pour le service suivant.',
              style: TextStyle(fontSize: 12, color: Neon.gris),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Clôturer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _envoi = true);
    try {
      final rapport = await ref.read(actionsManagerProvider).cloturerArrete({
        for (final entree in reels.entries)
          if (entree.key.agentId != null) entree.key.agentId!: entree.value!,
      });
      for (final c in _comptages.values) {
        c.clear();
      }
      if (!mounted) return;
      setState(() => _envoi = false);
      await afficherRapportArrete(context, rapport);
    } on Failure catch (f) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      if (mounted && _envoi) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enCours = ref.watch(arreteEnCoursProvider);
    final historique = ref.watch(historiqueArretesProvider).valueOrNull ?? const <ArreteCaisse>[];

    return RefreshIndicator(
      onRefresh: () {
        ref.invalidate(historiqueArretesProvider);
        return ref.refresh(arreteEnCoursProvider.future);
      },
      child: enCours.when(
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [
          Padding(padding: const EdgeInsets.all(32), child: Text('$e', textAlign: TextAlign.center)),
        ]),
        data: (e) {
          final tousComptes = e.agents.every((a) => _reel(a) != null);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              _EnTeteArrete(e),
              if (e.nbNonEncaissees > 0) ...[
                const SizedBox(height: 10),
                _Reportees(e),
              ],
              const SizedBox(height: 14),
              if (e.agents.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Aucun encaissement depuis le dernier arrêté.',
                      textAlign: TextAlign.center, style: TextStyle(color: Neon.gris)),
                )
              else
                for (final a in e.agents) ...[
                  _CarteAgent(agent: a, champ: _champ(a), reel: _reel(a)),
                  const SizedBox(height: 10),
                ],
              const SizedBox(height: 6),
              FilledButton.icon(
                key: const ValueKey('cloturer-journee'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                onPressed: _envoi || !tousComptes ? null : () => _cloturer(e),
                icon: _envoi
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : const Icon(Icons.lock_clock),
                label: const Text('Valider et clôturer la journée'),
              ),
              if (!tousComptes)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Saisissez les espèces comptées pour chaque agent pour pouvoir clôturer.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Neon.gris),
                  ),
                ),
              const SizedBox(height: 24),
              // Bilan du mois : primes suggérées, ajustables et validées par le manager.
              const SectionPrimes(),
              const SizedBox(height: 24),
              const Text('Arrêtés précédents',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Neon.texte)),
              const SizedBox(height: 8),
              if (historique.isEmpty)
                const Text('Aucun arrêté clôturé pour le moment.', style: TextStyle(color: Neon.gris))
              else
                for (final h in historique) _LigneHistorique(h),
            ],
          );
        },
      ),
    );
  }
}

class _EnTeteArrete extends StatelessWidget {
  const _EnTeteArrete(this.e);

  final ArreteEnCours e;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(Neon.emeraude.withValues(alpha: 0.06), Neon.carte),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Neon.emeraude.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Arrêté de caisse — période en cours',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Neon.texte)),
          const SizedBox(height: 2),
          Text('Depuis le ${_date.format(e.debut)}', style: const TextStyle(fontSize: 12, color: Neon.gris)),
          const SizedBox(height: 12),
          Text(
            Fcfa.formater(e.totalEncaisse),
            key: const ValueKey('total-periode-caisse'),
            style: Neon.chiffres.copyWith(fontSize: 28, fontWeight: FontWeight.w700, color: Neon.emeraude),
          ),
          const Text('encaissés', style: TextStyle(fontSize: 12, color: Neon.gris)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 18,
            runSpacing: 4,
            children: [
              _Chiffre('Espèces', e.totalEspeces),
              _Chiffre('Mobile Money', e.totalMobileMoney),
              if (e.totalCarte > 0) _Chiffre('Carte', e.totalCarte),
              _Chiffre('Agents', e.agents.length, montant: false),
            ],
          ),
        ],
      ),
    );
  }
}

class _Chiffre extends StatelessWidget {
  const _Chiffre(this.libelle, this.valeur, {this.montant = true});

  final String libelle;
  final int valeur;
  final bool montant;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(libelle, style: const TextStyle(fontSize: 11, color: Neon.gris)),
        Text(montant ? Fcfa.formater(valeur) : '$valeur',
            style: Neon.chiffres.copyWith(fontSize: 14, fontWeight: FontWeight.w700, color: Neon.texte)),
      ],
    );
  }
}

class _Reportees extends StatelessWidget {
  const _Reportees(this.e);

  final ArreteEnCours e;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Neon.ambre.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Neon.ambre.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber, color: Neon.ambre, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${e.nbNonEncaissees} commande(s) non encaissée(s) · ${Fcfa.formater(e.montantNonEncaisse)}\n'
              '${e.nonEncaissees.map((n) => '${n.nom} : ${n.nb} (${Fcfa.formater(n.montant)})').join(' · ')}\n'
              'Encaissez-les ou annulez-les ; sinon elles seront reportées au service suivant.',
              style: const TextStyle(fontSize: 12.5, color: Neon.texte, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _CarteAgent extends StatelessWidget {
  const _CarteAgent({required this.agent, required this.champ, required this.reel});

  final AgentCaisse agent;
  final TextEditingController champ;
  final int? reel;

  @override
  Widget build(BuildContext context) {
    final a = agent;
    final ecart = reel == null ? null : reel! - a.especes;
    final etat = ecart == null ? null : libelleEcart(ecart);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Neon.carte,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: etat?.$2.withValues(alpha: 0.5) ?? Neon.bordure),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.nom, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Neon.texte)),
                    Text(
                      '${RoleEmploye.depuisBase(a.role).libelle} · ${a.nb} encaissement${a.nb > 1 ? 's' : ''}',
                      style: const TextStyle(fontSize: 12, color: Neon.gris),
                    ),
                  ],
                ),
              ),
              Text(Fcfa.formater(a.total),
                  style: Neon.chiffres.copyWith(fontSize: 16, fontWeight: FontWeight.w700, color: Neon.texte)),
            ],
          ),
          const Divider(height: 20),
          _LigneMontant('Espèces (théorique)', a.especes, gras: true),
          _LigneMontant('Mobile Money', a.mobileMoney),
          if (a.carte > 0) _LigneMontant('Carte', a.carte),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('comptage-${a.agentId}'),
                  controller: champ,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Espèces remises (comptées)',
                    suffixText: 'FCFA',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: etat == null
                    ? const Text('À compter', style: TextStyle(color: Neon.gris))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(etat.$3, size: 18, color: etat.$2),
                          const SizedBox(width: 4),
                          Text(etat.$1, style: TextStyle(color: etat.$2, fontWeight: FontWeight.w700)),
                        ],
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LigneMontant extends StatelessWidget {
  const _LigneMontant(this.libelle, this.montant, {this.gras = false});

  final String libelle;
  final int montant;
  final bool gras;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(libelle, style: TextStyle(fontSize: 13, color: gras ? Neon.texte : Neon.gris))),
          Text(
            Fcfa.formater(montant),
            style: Neon.chiffres.copyWith(
              fontSize: 13,
              fontWeight: gras ? FontWeight.w700 : FontWeight.w500,
              color: Neon.texte,
            ),
          ),
        ],
      ),
    );
  }
}

class _LigneHistorique extends StatelessWidget {
  const _LigneHistorique(this.h);

  final ArreteCaisse h;

  @override
  Widget build(BuildContext context) {
    final (libelle, couleur, icone) = libelleEcart(h.ecartTotal);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => afficherRapportArrete(context, h),
        leading: Icon(icone, color: couleur),
        title: Text('${_date.format(h.debut)} → ${_date.format(h.fin)}'),
        subtitle: Text('${Fcfa.formater(h.totalEncaisse)} encaissés · $libelle'
            '${h.cloturePar == null ? '' : ' · par ${h.cloturePar}'}'),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

/// Rapport financier d'un arrêté (après clôture ou depuis l'historique).
Future<void> afficherRapportArrete(BuildContext context, ArreteCaisse r) => showDialog<void>(
      context: context,
      builder: (context) {
        final (libelle, couleur, _) = libelleEcart(r.ecartTotal);
        return AlertDialog(
          title: const Text('Rapport de clôture'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Du ${_date.format(r.debut)} au ${_date.format(r.fin)}'
                      '${r.cloturePar == null ? '' : '\nClôturé par ${r.cloturePar}'}',
                      style: const TextStyle(fontSize: 12, color: Neon.gris)),
                  const SizedBox(height: 12),
                  _LigneMontant('Total encaissé (${r.nbEncaissements})', r.totalEncaisse, gras: true),
                  _LigneMontant('Espèces attendues', r.totalEspeces),
                  _LigneMontant('Espèces comptées', r.totalReelEspeces),
                  _LigneMontant('Mobile Money', r.totalMobileMoney),
                  if (r.totalCarte > 0) _LigneMontant('Carte', r.totalCarte),
                  const SizedBox(height: 6),
                  Text(libelle, key: const ValueKey('ecart-rapport'),
                      style: TextStyle(color: couleur, fontWeight: FontWeight.w800)),
                  if (r.nbNonEncaissees > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${r.nbNonEncaissees} commande(s) non encaissée(s) reportée(s) · ${Fcfa.formater(r.montantNonEncaisse)}',
                        style: const TextStyle(color: Neon.ambre, fontSize: 12.5),
                      ),
                    ),
                  const Divider(height: 24),
                  for (final a in r.agents)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.nom, style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(
                                  'Espèces ${Fcfa.formater(a.especes)} · comptées ${Fcfa.formater(a.reel ?? 0)}'
                                  ' · Mobile ${Fcfa.formater(a.mobileMoney)}',
                                  style: const TextStyle(fontSize: 12, color: Neon.gris),
                                ),
                              ],
                            ),
                          ),
                          if (a.ecart != null)
                            Text(libelleEcart(a.ecart!).$1,
                                style: TextStyle(color: libelleEcart(a.ecart!).$2, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Terminer'))],
        );
      },
    );

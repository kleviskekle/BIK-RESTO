import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/paie_serveuses.dart';
import '../controllers/paie_serveuses_providers.dart';

final _jourMois = DateFormat('d MMM', 'fr');
final _cle = DateFormat('yyyy-MM-dd');
final _dateHeure = DateFormat('dd/MM à HH:mm', 'fr');

// ═════════════════════════════════════════════════════════════════════════════
// Section « Paie serveuses » : pour chaque serveuse et chaque semaine (lundi ->
// dimanche), pourboires + commissions du Menu Top gagnés, déjà remis et reste
// à payer. Le bouton Payer enregistre la remise dans les deux portefeuilles.
// ═════════════════════════════════════════════════════════════════════════════

class VuePaieServeuses extends ConsumerStatefulWidget {
  const VuePaieServeuses({super.key});

  @override
  ConsumerState<VuePaieServeuses> createState() => _VuePaieServeusesState();
}

class _VuePaieServeusesState extends ConsumerState<VuePaieServeuses> {
  /// Un jour de la semaine affichée (AAAA-MM-JJ) ; null = semaine en cours.
  String? _jour;

  void _allerA(DateTime lundi, {required bool enCours}) =>
      setState(() => _jour = enCours ? null : _cle.format(lundi));

  @override
  Widget build(BuildContext context) {
    final etat = ref.watch(paieServeusesProvider(_jour));
    return RefreshIndicator(
      onRefresh: () => ref.refresh(paieServeusesProvider(_jour).future),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: etat.when(
          skipLoadingOnReload: true,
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
                    onPressed: () => ref.invalidate(paieServeusesProvider(_jour)),
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            ),
          ],
          data: (p) => _contenu(context, p),
        ),
      ),
    );
  }

  List<Widget> _contenu(BuildContext context, PaieServeuses p) {
    final lundiCourant = p.historique.isNotEmpty ? p.historique.first.debut : p.debut;
    final precedente = DateTime(p.debut.year, p.debut.month, p.debut.day - 7);
    final suivante = DateTime(p.debut.year, p.debut.month, p.debut.day + 7);
    return [
      _Carte(
        child: Row(
          children: [
            IconButton(
              tooltip: 'Semaine précédente',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _allerA(precedente, enCours: false),
            ),
            Expanded(
              child: Column(
                children: [
                  Text(
                    'Semaine du ${_jourMois.format(p.debut)} au ${_jourMois.format(p.fin)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Neon.texte, fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  if (p.enCours)
                    const Text('Semaine en cours',
                        style: TextStyle(color: Neon.emeraude, fontSize: 11, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Semaine suivante',
              icon: const Icon(Icons.chevron_right),
              onPressed: p.enCours
                  ? null
                  : () => _allerA(suivante, enCours: !suivante.isBefore(lundiCourant)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(child: _Chiffre(libelle: 'Gagné cette semaine', valeur: p.duSemaineFcfa, couleur: Neon.emeraude)),
          const SizedBox(width: 10),
          Expanded(child: _Chiffre(libelle: 'Remis cette semaine', valeur: p.remisSemaineFcfa, couleur: Neon.texte)),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          if (!p.enCours) ...[
            Expanded(
              child: _Chiffre(
                  libelle: 'Restait à payer le ${_jourMois.format(p.fin)}',
                  valeur: p.resteFinSemaineFcfa,
                  couleur: Neon.gris),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: _Chiffre(libelle: "Reste à payer aujourd'hui", valeur: p.resteAPayerFcfa, couleur: Neon.ambre),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        'Pourboires et commissions du Menu Top, annulations déduites. '
        'Payer enregistre la remise : le portefeuille de la serveuse baisse d\'autant.',
        style: TextStyle(color: Neon.gris, fontSize: 11),
      ),
      const SizedBox(height: 16),
      const _Titre('SERVEUSES'),
      if (p.serveuses.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text('Aucune serveuse active dans cet établissement.',
              style: TextStyle(color: Neon.gris), textAlign: TextAlign.center),
        ),
      for (final s in p.serveuses) _CarteServeuse(serveuse: s, semaine: p),
      if (p.historique.isNotEmpty) ...[
        const SizedBox(height: 16),
        const _Titre('8 DERNIÈRES SEMAINES'),
        _Carte(
          child: Column(
            children: [
              for (final h in p.historique)
                InkWell(
                  onTap: () => _allerA(h.debut, enCours: h.debut == lundiCourant),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Du ${_jourMois.format(h.debut)} au '
                            '${_jourMois.format(DateTime(h.debut.year, h.debut.month, h.debut.day + 6))}',
                            style: TextStyle(
                              color: Neon.texte,
                              fontSize: 13,
                              fontWeight: h.debut == p.debut ? FontWeight.w800 : FontWeight.w500,
                            ),
                          ),
                        ),
                        Text('Gagné ${Fcfa.formater(h.duFcfa)}',
                            style: const TextStyle(color: Neon.emeraude, fontSize: 12)),
                        const SizedBox(width: 12),
                        Text('Remis ${Fcfa.formater(h.remisFcfa)}',
                            style: TextStyle(color: Neon.gris, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ];
  }
}

class _CarteServeuse extends ConsumerWidget {
  const _CarteServeuse({required this.serveuse, required this.semaine});
  final PaieServeuse serveuse;
  final PaieServeuses semaine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = serveuse;
    final gains = [
      'Pourboires ${Fcfa.formater(s.pourboiresFcfa)}'
          '${s.produits > 0 ? ' (${s.produits} produit${s.produits > 1 ? 's' : ''})' : ''}',
      'Commissions Top ${Fcfa.formater(s.commissionsFcfa)}'
          '${s.nbCommissions > 0 ? ' (${s.nbCommissions})' : ''}',
      if (s.ajustementsFcfa != 0) 'Ajustements ${Fcfa.formater(s.ajustementsFcfa)}',
    ];
    final bilan = [
      'Gagné ${Fcfa.formater(s.duSemaineFcfa)}',
      'Remis ${Fcfa.formater(s.remisSemaineFcfa)}',
      if (!semaine.enCours) 'Restait ${Fcfa.formater(s.resteFinSemaineFcfa)}',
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
                  Text(gains.join(' · '), style: TextStyle(color: Neon.gris, fontSize: 11)),
                  const SizedBox(height: 2),
                  Text(bilan.join(' · '),
                      style: TextStyle(color: Neon.texte, fontSize: 11, fontWeight: FontWeight.w600)),
                  if (s.dernierPaiementLe != null)
                    Text('Dernière remise le ${_dateHeure.format(s.dernierPaiementLe!)}',
                        style: TextStyle(color: Neon.gris, fontSize: 11)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('Reste à payer', style: TextStyle(color: Neon.gris, fontSize: 10)),
                Text(
                  Fcfa.formater(s.resteAPayerFcfa),
                  style: const TextStyle(color: Neon.ambre, fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                FilledButton.tonal(
                  onPressed: s.aPayer ? () => _payer(context, ref) : null,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Text('Payer'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Le manager paie la serveuse en main propre : on enregistre la remise du
  /// pourboire et des commissions (montants modifiables, l'un peut être 0).
  Future<void> _payer(BuildContext context, WidgetRef ref) async {
    final s = serveuse;
    final dispoPourboire = s.soldePourboireFcfa < 0 ? 0 : s.soldePourboireFcfa;
    final dispoCommission = s.soldeCommissionFcfa < 0 ? 0 : s.soldeCommissionFcfa;
    final montants = await showDialog<(int, int)>(
      context: context,
      builder: (_) => _DialoguePaie(
        nom: s.nom,
        reste: s.resteAPayerFcfa,
        dispoPourboire: dispoPourboire,
        dispoCommission: dispoCommission,
      ),
    );
    if (montants == null || !context.mounted) return;
    final (pourboire, commission) = montants;
    if (pourboire + commission <= 0) {
      _erreur(context, 'Indiquez un montant à remettre.');
      return;
    }
    try {
      final soldes = await ref
          .read(paieServeusesRepositoryProvider)
          .payer(utilisateurId: s.id, pourboire: pourboire, commission: commission);
      ref.invalidate(paieServeusesProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${Fcfa.formater(pourboire + commission)} remis à ${s.nom}. '
              'Reste : ${Fcfa.formater(soldes.resteFcfa)}'),
          backgroundColor: Neon.emeraude,
        ));
      }
    } on Failure catch (f) {
      if (context.mounted) _erreur(context, f.message);
    }
  }
}

/// Saisie des montants remis (les contrôleurs vivent avec la boîte de
/// dialogue, pour ne pas être libérés pendant son animation de fermeture).
class _DialoguePaie extends StatefulWidget {
  const _DialoguePaie({
    required this.nom,
    required this.reste,
    required this.dispoPourboire,
    required this.dispoCommission,
  });
  final String nom;
  final int reste;
  final int dispoPourboire;
  final int dispoCommission;

  @override
  State<_DialoguePaie> createState() => _DialoguePaieState();
}

class _DialoguePaieState extends State<_DialoguePaie> {
  late final _pourboire = TextEditingController(text: '${widget.dispoPourboire}');
  late final _commission = TextEditingController(text: '${widget.dispoCommission}');

  @override
  void dispose() {
    _pourboire.dispose();
    _commission.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Payer ${widget.nom}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Reste à payer : ${Fcfa.formater(widget.reste)}'),
              const SizedBox(height: 12),
              TextField(
                controller: _pourboire,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Pourboire remis',
                  suffixText: 'FCFA',
                  helperText: 'Dû : ${Fcfa.formater(widget.dispoPourboire)}',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _commission,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Commissions Top remises',
                  suffixText: 'FCFA',
                  helperText: 'Dû : ${Fcfa.formater(widget.dispoCommission)}',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              (int.tryParse(_pourboire.text) ?? 0, int.tryParse(_commission.text) ?? 0),
            ),
            child: const Text('Confirmer la remise'),
          ),
        ],
      );
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(texte,
            style: TextStyle(color: Neon.gris, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
      );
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

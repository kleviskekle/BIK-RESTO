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
final _dateLongue = DateFormat('EEE d MMM yyyy à HH:mm', 'fr');

// ═════════════════════════════════════════════════════════════════════════════
// Section « Pourboires » (manager et admin) : montant par produit vendu,
// pourboire en cours de chaque serveuse, remise du pourboire (le solde
// redescend d'autant) et historique de ce qui a déjà été versé.
// ═════════════════════════════════════════════════════════════════════════════

class VuePourboires extends ConsumerWidget {
  const VuePourboires({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(pourboiresEquipeProvider);
    return RefreshIndicator(
      onRefresh: () {
        ref.invalidate(remisesPourboireProvider);
        return ref.refresh(pourboiresEquipeProvider.future);
      },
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
      if (p.separe) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('POURBOIRE PAR PRODUIT VENDU',
              style: TextStyle(color: Neon.gris, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
        ),
        _CartePart(
          titre: 'Restaurant',
          icone: Icons.restaurant_rounded,
          unite: 'produit',
          reglages: p.restaurant,
          jourFcfa: p.totalJourRestaurant,
          onModifier: () => _modifierPart(context, ref, p, biere: false),
        ),
        const SizedBox(height: 8),
        _CartePart(
          titre: 'Bière',
          icone: Icons.sports_bar_rounded,
          unite: 'bière',
          reglages: p.biere!,
          jourFcfa: p.totalJourBiere,
          onModifier: () => _modifierPart(context, ref, p, biere: true),
        ),
        const SizedBox(height: 8),
        _CarteCategories(activites: p.activites),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            "Les deux parts s'additionnent dans le même pourboire de la serveuse. Crédité "
            "à l'encaissement de chaque commande, retiré si la commande est annulée."
            '${p.palierVentes > 0 ? ' Félicitations tous les ${Fcfa.formater(p.palierVentes)} de ventes du jour.' : ''}',
            style: TextStyle(color: Neon.gris, fontSize: 11),
          ),
        ),
      ] else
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
                  if (p.montantParProduit > 0 && p.aPalier) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Puis ${Fcfa.formater(p.montantAuDela)} par produit au-delà de '
                      '${p.palierProduits} produits dans la journée',
                      style: const TextStyle(color: Neon.ambre, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                  if (p.montantParProduit > 0 && p.aPalierPrix) ...[
                    const SizedBox(height: 2),
                    Text(
                      '${Fcfa.formater(p.montantProduitCher)} par produit à partir de '
                      '${Fcfa.formater(p.seuilPrix)} (le plus élevé des deux compte)',
                      style: const TextStyle(color: Neon.ambre, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                  if (p.palierVentes > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Félicitations tous les ${Fcfa.formater(p.palierVentes)} de ventes du jour',
                      style: TextStyle(color: Neon.gris, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    "Crédité à la serveuse à l'encaissement de chaque commande, "
                    'retiré si la commande est annulée.',
                    style: TextStyle(color: Neon.gris, fontSize: 11),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Le pourboire séparé restaurant / bière sera disponible après la mise à jour '
                    'de la base (migration 091).',
                    style: TextStyle(color: Neon.gris, fontSize: 11, fontStyle: FontStyle.italic),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => _modifierPart(context, ref, p, biere: false),
              child: const Text('Modifier'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(child: _Chiffre(libelle: 'En cours (à remettre)', valeur: p.totalSolde, couleur: Neon.ambre)),
          const SizedBox(width: 10),
          Expanded(child: _Chiffre(libelle: 'Déjà versé', valeur: p.totalPaye, couleur: Neon.texte)),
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
      for (final s in p.serveuses) _CarteServeuse(serveuse: s, separe: p.separe),
      if (p.serveuses.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 4),
          child: Text("Touchez une serveuse pour voir tout ce qui lui a déjà été versé.",
              style: TextStyle(color: Neon.gris, fontSize: 11)),
        ),
      const SizedBox(height: 16),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text('DÉJÀ VERSÉ (DERNIÈRES REMISES)',
            style: TextStyle(color: Neon.gris, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
      ),
      const _ListeRemises(utilisateurId: null, limite: 15),
    ];
  }

  /// Réglages d'une part : restaurant (avec le pas des félicitations) ou
  /// bière. Avant la migration 091, la part restaurant est la seule.
  Future<void> _modifierPart(BuildContext context, WidgetRef ref, PourboiresEquipe p,
      {required bool biere}) async {
    final r = biere ? p.biere! : p.restaurant;
    final unite = biere ? 'bière' : 'produit';
    final base = TextEditingController(text: '${r.montantParProduit}');
    final palier = TextEditingController(text: '${r.palierProduits}');
    final auDela = TextEditingController(text: '${r.montantAuDela}');
    final seuilPrix = TextEditingController(text: '${r.seuilPrix}');
    final cher = TextEditingController(text: '${r.montantProduitCher}');
    final ventes = TextEditingController(text: '${p.palierVentes}');
    Widget champ(TextEditingController c, String libelle, String suffixe, {String? aide, bool focus = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: c,
            autofocus: focus,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: libelle, suffixText: suffixe, helperText: aide),
          ),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(!p.separe
            ? 'Réglages du pourboire'
            : biere
                ? 'Pourboire bière'
                : 'Pourboire restaurant'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              champ(base, 'Par $unite vendu${biere ? 'e' : ''}', 'FCFA',
                  aide: biere ? '0 = pas de pourboire sur la bière' : '0 = pourboire désactivé', focus: true),
              champ(palier, 'Palier : nombre de ${unite}s par jour', '${unite}s', aide: '0 = pas de palier'),
              champ(auDela, 'Par $unite au-delà du palier', 'FCFA'),
              champ(seuilPrix, 'Produit cher : à partir de', 'FCFA', aide: '0 = pas de palier par prix'),
              champ(cher, 'Par produit cher', 'FCFA',
                  aide: "S'applique aux prochaines commandes encaissées."),
              if (!biere)
                champ(ventes, 'Félicitations tous les', 'FCFA de ventes',
                    aide: '0 = pas de message de félicitations'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enregistrer')),
        ],
      ),
    );
    final montant = int.tryParse(base.text);
    final seuil = int.tryParse(palier.text);
    final haut = int.tryParse(auDela.text);
    final seuilPx = int.tryParse(seuilPrix.text);
    final montantCher = int.tryParse(cher.text);
    final palierVentes = int.tryParse(ventes.text);
    for (final c in [base, palier, auDela, seuilPrix, cher, ventes]) {
      c.dispose();
    }
    if (ok != true || !context.mounted) return;
    if (montant == null ||
        seuil == null ||
        haut == null ||
        seuilPx == null ||
        montantCher == null ||
        (!biere && palierVentes == null)) {
      _erreur(context, 'Remplissez tous les champs.');
      return;
    }
    try {
      final repo = ref.read(pourboiresEquipeRepositoryProvider);
      if (biere) {
        await repo.enregistrerParametresBiere(
          montant: montant,
          palier: seuil,
          montantAuDela: haut,
          seuilPrix: seuilPx,
          montantProduitCher: montantCher,
        );
      } else {
        await repo.enregistrerParametres(
          montant: montant,
          palier: seuil,
          montantAuDela: haut,
          seuilPrix: seuilPx,
          montantProduitCher: montantCher,
          palierVentes: palierVentes!,
        );
      }
      ref.invalidate(pourboiresEquipeProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(!p.separe
              ? 'Réglages du pourboire enregistrés'
              : biere
                  ? 'Pourboire bière enregistré'
                  : 'Pourboire restaurant enregistré'),
          backgroundColor: Neon.emeraude,
        ));
      }
    } on Failure catch (f) {
      if (context.mounted) _erreur(context, f.message);
    }
  }
}

/// Une part du pourboire (restaurant ou bière) : ses réglages, ce que
/// l'équipe y a gagné aujourd'hui et le bouton pour la modifier.
class _CartePart extends StatelessWidget {
  const _CartePart({
    required this.titre,
    required this.icone,
    required this.unite,
    required this.reglages,
    required this.jourFcfa,
    required this.onModifier,
  });

  final String titre;
  final IconData icone;
  final String unite;
  final ReglagesPartPourboire reglages;
  final int jourFcfa;
  final VoidCallback onModifier;

  @override
  Widget build(BuildContext context) {
    final r = reglages;
    return _Carte(
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: Neon.ambre.withValues(alpha: 0.15),
            child: Icon(icone, color: Neon.ambre, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titre, style: TextStyle(color: Neon.gris, fontSize: 12)),
                const SizedBox(height: 2),
                Text(
                  r.actif ? '${Fcfa.formater(r.montantParProduit)} par $unite' : 'Désactivé',
                  style: TextStyle(color: Neon.texte, fontSize: 20, fontWeight: FontWeight.w800),
                ),
                if (r.actif && r.aPalier)
                  Text(
                    'Puis ${Fcfa.formater(r.montantAuDela)} au-delà de ${r.palierProduits} ${unite}s dans la journée',
                    style: const TextStyle(color: Neon.ambre, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                if (r.actif && r.aPalierPrix)
                  Text(
                    '${Fcfa.formater(r.montantProduitCher)} par produit à partir de ${Fcfa.formater(r.seuilPrix)}',
                    style: const TextStyle(color: Neon.ambre, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                const SizedBox(height: 2),
                Text("Équipe aujourd'hui : +${Fcfa.formater(jourFcfa)}",
                    style: TextStyle(color: Neon.gris, fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: onModifier, child: const Text('Modifier')),
        ],
      ),
    );
  }
}

/// Catégories du menu : celles cochées comptent dans la part bière, les
/// autres dans la part restaurant.
class _CarteCategories extends ConsumerStatefulWidget {
  const _CarteCategories({required this.activites});
  final List<ActivitePourboire> activites;

  @override
  ConsumerState<_CarteCategories> createState() => _CarteCategoriesState();
}

class _CarteCategoriesState extends ConsumerState<_CarteCategories> {
  final _enCours = <String>{};

  Future<void> _basculer(ActivitePourboire a, bool biere) async {
    setState(() => _enCours.add(a.id));
    try {
      await ref.read(pourboiresEquipeRepositoryProvider).definirPartActivite(activiteId: a.id, biere: biere);
      ref.invalidate(pourboiresEquipeProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${a.nom} compte maintenant dans la part ${biere ? 'bière' : 'restaurant'}'),
          backgroundColor: Neon.emeraude,
        ));
      }
    } on Failure catch (f) {
      if (mounted) _erreur(context, f.message);
    } finally {
      if (mounted) setState(() => _enCours.remove(a.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Carte(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Catégories comptées en bière',
              style: TextStyle(color: Neon.texte, fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text('Les catégories non cochées comptent dans la part restaurant.',
              style: TextStyle(color: Neon.gris, fontSize: 11)),
          const SizedBox(height: 6),
          if (widget.activites.isEmpty)
            Text('Aucune catégorie dans le menu.', style: TextStyle(color: Neon.gris, fontSize: 12)),
          for (final a in widget.activites)
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${a.icone == null || a.icone!.isEmpty ? '' : '${a.icone} '}${a.nom}',
                    style: TextStyle(color: Neon.texte, fontSize: 13)),
                subtitle: Text(a.biere ? 'Bière' : 'Restaurant',
                    style: TextStyle(color: a.biere ? Neon.ambre : Neon.gris, fontSize: 11)),
                value: a.biere,
                onChanged: _enCours.contains(a.id) ? null : (v) => _basculer(a, v),
              ),
            ),
        ],
      ),
    );
  }
}

class _CarteServeuse extends ConsumerWidget {
  const _CarteServeuse({required this.serveuse, this.separe = false});
  final PourboireServeuse serveuse;
  final bool separe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = serveuse;
    final details = [
      "Aujourd'hui +${Fcfa.formater(s.jourFcfa)}"
          '${separe && s.jourFcfa != 0 ? ' (resto ${Fcfa.formater(s.jourRestaurantFcfa)} · bière ${Fcfa.formater(s.jourBiereFcfa)})' : s.produitsJour > 0 ? ' (${s.produitsJour} produit${s.produitsJour > 1 ? 's' : ''})' : ''}',
      '7 jours +${Fcfa.formater(s.semaineFcfa)}',
      'Déjà versé ${Fcfa.formater(s.totalPayeFcfa)}',
      if (s.dernierPaiementLe != null) 'dernière remise le ${_dateFormat.format(s.dernierPaiementLe!)}',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _Carte(
        onTap: () => _ouvrirHistorique(context, s),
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
                Text('En cours', style: TextStyle(color: Neon.gris, fontSize: 10)),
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
      ref.invalidate(remisesPourboireProvider);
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
  const _Carte({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final contenu = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Neon.bordure),
      ),
      child: child,
    );
    if (onTap == null) return contenu;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: contenu,
      ),
    );
  }
}

/// Détail d'une serveuse : pourboire en cours et tout ce qui lui a déjà été
/// remis (date, montant, qui a remis).
Future<void> _ouvrirHistorique(BuildContext context, PourboireServeuse s) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.35,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(s.nom,
              style: TextStyle(color: Neon.texte, fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _Chiffre(libelle: 'En cours (à remettre)', valeur: s.solde, couleur: Neon.ambre)),
              const SizedBox(width: 10),
              Expanded(child: _Chiffre(libelle: 'Déjà versé au total', valeur: s.totalPayeFcfa, couleur: Neon.texte)),
            ],
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('HISTORIQUE DES REMISES',
                style: TextStyle(color: Neon.gris, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
          ),
          _ListeRemises(utilisateurId: s.id, limite: 200, afficherServeuse: false),
        ],
      ),
    ),
  );
}

/// Liste des pourboires déjà remis (toutes les serveuses si [utilisateurId]
/// est null).
class _ListeRemises extends ConsumerWidget {
  const _ListeRemises({
    required this.utilisateurId,
    required this.limite,
    this.afficherServeuse = true,
  });

  final String? utilisateurId;
  final int limite;
  final bool afficherServeuse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etat = ref.watch(remisesPourboireProvider(utilisateurId));
    return etat.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => _Carte(
        child: Row(
          children: [
            Icon(Icons.info_outline, color: Neon.gris, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                e is ServeurFailure && e.message.contains('Fonctions SQL absentes')
                    ? "L'historique des remises sera visible après la mise à jour de la base (migration 088)."
                    : '$e',
                style: TextStyle(color: Neon.gris, fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(remisesPourboireProvider(utilisateurId)),
              child: const Text('Réessayer'),
            ),
          ],
        ),
      ),
      data: (remises) {
        if (remises.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text('Aucun pourboire versé pour le moment.',
                style: TextStyle(color: Neon.gris), textAlign: TextAlign.center),
          );
        }
        final affichees = remises.take(limite).toList();
        return _Carte(
          child: Column(
            children: [
              for (var i = 0; i < affichees.length; i++) ...[
                if (i > 0) Divider(height: 16, color: Neon.bordure),
                _LigneRemise(remise: affichees[i], afficherServeuse: afficherServeuse),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _LigneRemise extends StatelessWidget {
  const _LigneRemise({required this.remise, required this.afficherServeuse});
  final RemisePourboire remise;
  final bool afficherServeuse;

  @override
  Widget build(BuildContext context) {
    final r = remise;
    final quand = r.le == null ? '' : _dateLongue.format(r.le!);
    final par = r.remisPar.isEmpty ? '' : 'remis par ${r.remisPar}';
    return Row(
      children: [
        const Icon(Icons.check_circle_outline, color: Neon.emeraude, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                afficherServeuse ? r.serveuse : quand,
                style: TextStyle(color: Neon.texte, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              Text(
                [if (afficherServeuse) quand, if (par.isNotEmpty) par].join(' · '),
                style: TextStyle(color: Neon.gris, fontSize: 11),
              ),
            ],
          ),
        ),
        Text(
          Fcfa.formater(r.montantFcfa),
          style: const TextStyle(color: Neon.emeraude, fontSize: 14, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

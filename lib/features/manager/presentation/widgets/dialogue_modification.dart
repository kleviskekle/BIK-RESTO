import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/fcfa.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../../serveuse/domain/entities/produit.dart';
import '../../domain/entities/manager_entities.dart';
import '../controllers/manager_providers.dart';

/// Modifier les quantités, retirer ou ajouter des articles.
/// Les articles augmentés ou ajoutés repartent en cuisine.
class DialogueModification extends ConsumerStatefulWidget {
  const DialogueModification({super.key, required this.commande});

  final CommandeManager commande;

  @override
  ConsumerState<DialogueModification> createState() => _DialogueModificationState();
}

class _Ligne {
  _Ligne(this.produitId, this.nom, this.prix, this.quantite);

  final String produitId;
  final String nom;
  final int prix;
  int quantite;
}

class _DialogueModificationState extends ConsumerState<DialogueModification> {
  late final List<_Ligne> _lignes = [
    for (final l in widget.commande.lignes) _Ligne(l.produitId, l.produit, l.prixUnitaire, l.quantite),
  ];
  bool _envoi = false;

  int get _total => _lignes.fold(0, (t, l) => t + l.prix * l.quantite);

  bool get _vide => _lignes.every((l) => l.quantite == 0);

  bool get _change {
    final origine = {for (final l in widget.commande.lignes) l.produitId: l.quantite};
    final actuel = {
      for (final l in _lignes)
        if (l.quantite > 0) l.produitId: l.quantite
    };
    return origine.length != actuel.length || origine.entries.any((e) => actuel[e.key] != e.value);
  }

  void _ajouter(Produit p) {
    setState(() {
      final existante = _lignes.where((l) => l.produitId == p.id).firstOrNull;
      if (existante != null) {
        existante.quantite++;
      } else {
        _lignes.add(_Ligne(p.id, p.nom, p.prix, 1));
      }
    });
  }

  Future<void> _enregistrer() async {
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsManagerProvider).modifier(
        widget.commande,
        {for (final l in _lignes) l.produitId: l.quantite},
      ),
      messageSucces: 'Commande n°${widget.commande.numero} modifiée',
    );
    if (!mounted) return;
    setState(() => _envoi = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final produits = ref.watch(produitsManagerProvider).valueOrNull ?? const <Produit>[];

    return AlertDialog(
      title: Text('Modifier la commande n°${widget.commande.numero ?? '–'}'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final l in _lignes)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        l.nom,
                        style: TextStyle(
                          decoration: l.quantite == 0 ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      subtitle: Text(Fcfa.formater(l.prix)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Retirer un',
                            onPressed: l.quantite == 0 ? null : () => setState(() => l.quantite--),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          SizedBox(
                            width: 28,
                            child: Text('${l.quantite}', textAlign: TextAlign.center),
                          ),
                          IconButton(
                            tooltip: 'Ajouter un',
                            onPressed: () => setState(() => l.quantite++),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            DropdownMenu<Produit>(
              width: 480,
              enableFilter: true,
              requestFocusOnTap: true,
              label: const Text('Ajouter un produit'),
              leadingIcon: const Icon(Icons.add),
              dropdownMenuEntries: [
                for (final p in produits.where((p) => p.disponible))
                  DropdownMenuEntry(value: p, label: '${p.nom} — ${Fcfa.formater(p.prix)}'),
              ],
              onSelected: (p) {
                if (p != null) _ajouter(p);
              },
            ),
            const Divider(height: 24),
            Row(
              children: [
                Text('Nouveau total', style: theme.textTheme.titleMedium),
                const Spacer(),
                Text(
                  Fcfa.formater(_total),
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            if (_vide)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Une commande ne peut pas être vide : utilisez « Annuler la commande ».',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
        FilledButton(
          onPressed: _change && !_vide && !_envoi ? _enregistrer : null,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

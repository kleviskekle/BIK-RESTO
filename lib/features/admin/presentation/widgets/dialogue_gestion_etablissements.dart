import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/failures.dart';
import '../../domain/entities/admin_entities.dart';
import '../controllers/admin_providers.dart';
import 'dialogue_creer_restaurant.dart';

Future<void> ouvrirGestionEtablissements(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _GestionEtablissements(),
    );

class _GestionEtablissements extends ConsumerWidget {
  const _GestionEtablissements();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final async = ref.watch(etablissementsProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scroll) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Établissements',
                      style: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
                FilledButton.icon(
                  onPressed: () => ouvrirDialogueCreerRestaurant(context),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Nouveau'),
                  style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: async.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(child: Text(e.toString())),
                data: (liste) => liste.isEmpty
                    ? const Center(child: Text('Aucun établissement'))
                    : ListView.separated(
                        controller: scroll,
                        itemCount: liste.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) =>
                            _LigneEtablissement(liste[i]),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LigneEtablissement extends ConsumerStatefulWidget {
  const _LigneEtablissement(this.etab);
  final Etablissement etab;

  @override
  ConsumerState<_LigneEtablissement> createState() => _LigneEtablissementState();
}

class _LigneEtablissementState extends ConsumerState<_LigneEtablissement> {
  bool _chargement = false;

  Future<void> _executer(Future<void> Function() action) async {
    setState(() => _chargement = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Opération réussie')),
      );
    } on Failure catch (f) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      if (mounted) setState(() => _chargement = false);
    }
  }

  Future<void> _confirmerSuppression() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Supprimer définitivement ?'),
        content: Text(
            '« ${widget.etab.nom} » sera effacé de façon permanente.\n\n'
            'Cette action est irréversible.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _executer(() => ref
        .read(actionsAdminProvider)
        .supprimerRestaurant(widget.etab.id));
  }

  @override
  Widget build(BuildContext context) {
    final actif = widget.etab.actif;
    return ListTile(
      leading: Icon(
        Icons.store_outlined,
        color: actif ? null : Colors.grey,
      ),
      title: Text(
        widget.etab.nom,
        style: TextStyle(
          color: actif ? null : Colors.grey,
          decoration: actif ? null : TextDecoration.lineThrough,
        ),
      ),
      subtitle: Text(
        actif ? '${widget.etab.activites.length} activité(s)' : 'Archivé',
        style: TextStyle(color: actif ? null : Colors.orange),
      ),
      trailing: _chargement
          ? const SizedBox(
              width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
          : PopupMenuButton<String>(
              onSelected: (action) {
                if (action == 'archiver') {
                  _executer(() => ref
                      .read(actionsAdminProvider)
                      .archiverRestaurant(widget.etab.id));
                } else if (action == 'restaurer') {
                  _executer(() => ref
                      .read(actionsAdminProvider)
                      .restaurerRestaurant(widget.etab.id));
                } else if (action == 'supprimer') {
                  _confirmerSuppression();
                }
              },
              itemBuilder: (_) => [
                if (actif)
                  const PopupMenuItem(
                    value: 'archiver',
                    child: ListTile(
                      leading: Icon(Icons.archive_outlined),
                      title: Text('Archiver'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  )
                else
                  const PopupMenuItem(
                    value: 'restaurer',
                    child: ListTile(
                      leading: Icon(Icons.unarchive_outlined),
                      title: Text('Restaurer'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                const PopupMenuItem(
                  value: 'supprimer',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline, color: Colors.red),
                    title: Text('Supprimer', style: TextStyle(color: Colors.red)),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
    );
  }
}

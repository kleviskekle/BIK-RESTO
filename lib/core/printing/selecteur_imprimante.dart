import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../theme/app_theme.dart';
import 'imprimante_config.dart';

// ── Bouton d'accès rapide dans l'AppBar ──────────────────────────────────────

/// Icône dans la barre du Manager : vert si une imprimante est configurée.
class BoutonImprimante extends ConsumerWidget {
  const BoutonImprimante({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final imprimante = ref.watch(imprimanteProvider);
    final auto = ref.watch(autoImpressionProvider);
    final couleur = imprimante != null && auto ? Neon.emeraude : null;
    return IconButton(
      tooltip: imprimante == null
          ? 'Configurer l\'imprimante thermique'
          : '${imprimante.name}${auto ? ' · auto' : ' · manuel'}',
      icon: Icon(Icons.print_outlined, color: couleur),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => const _DialogueImprimante(),
      ),
    );
  }
}

// ── Dialogue de configuration ─────────────────────────────────────────────────

class _DialogueImprimante extends ConsumerStatefulWidget {
  const _DialogueImprimante();

  @override
  ConsumerState<_DialogueImprimante> createState() => _DialogueImprimanteState();
}

class _DialogueImprimanteState extends ConsumerState<_DialogueImprimante> {
  List<Printer>? _imprimantes;
  bool _chargement = true;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    try {
      final liste = await Printing.listPrinters();
      if (mounted) {
        setState(() {
          _imprimantes = liste;
          _chargement = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _imprimantes = [];
          _chargement = false;
          _erreur = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectionnee = ref.watch(imprimanteProvider);
    final auto = ref.watch(autoImpressionProvider);
    final format = ref.watch(formatPapierProvider);

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.print_outlined),
          SizedBox(width: 10),
          Text('Imprimante thermique'),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Toggle impression automatique ──
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Impression automatique'),
              subtitle: const Text(
                'Le Manager imprime chaque nouvelle commande dès sa création.',
              ),
              value: auto,
              onChanged: (_) => ref.read(autoImpressionProvider.notifier).basculer(),
            ),
            const Divider(height: 16),
            // ── Format papier ──
            Row(
              children: [
                const Text('Format du papier : '),
                const SizedBox(width: 8),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 58, label: Text('58 mm')),
                    ButtonSegment(value: 80, label: Text('80 mm')),
                  ],
                  selected: {format},
                  onSelectionChanged: (s) =>
                      ref.read(formatPapierProvider.notifier).definir(s.first),
                ),
              ],
            ),
            const Divider(height: 20),
            // ── Liste des imprimantes ──
            Text(
              'IMPRIMANTE',
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(letterSpacing: 1.2, color: Neon.gris),
            ),
            const SizedBox(height: 8),
            if (_chargement)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_erreur != null)
              Text('Erreur : $_erreur',
                  style: TextStyle(color: Theme.of(context).colorScheme.error))
            else if (_imprimantes!.isEmpty)
              const Text('Aucune imprimante détectée sur cet appareil.')
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final p in _imprimantes!)
                        ListTile(
                          dense: true,
                          leading: Radio<String>(
                            value: p.url,
                            // ignore: deprecated_member_use
                            groupValue: selectionnee?.url,
                            // ignore: deprecated_member_use
                            onChanged: (_) =>
                                ref.read(imprimanteProvider.notifier).selectionner(p),
                          ),
                          title: Text(p.name,
                              style: const TextStyle(fontSize: 14)),
                          subtitle: p.location != null && p.location!.isNotEmpty
                              ? Text(p.location!,
                                  style: const TextStyle(fontSize: 12))
                              : null,
                          trailing: p.isDefault
                              ? const Tooltip(
                                  message: 'Imprimante par défaut du système',
                                  child: Icon(Icons.star_outline,
                                      size: 16, color: Neon.ambre),
                                )
                              : null,
                          onTap: () =>
                              ref.read(imprimanteProvider.notifier).selectionner(p),
                        ),
                    ],
                  ),
                ),
              ),
            // ── Bouton actualiser ──
            if (!_chargement)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Actualiser'),
                  onPressed: () {
                    setState(() { _chargement = true; _erreur = null; });
                    _charger();
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (selectionnee != null)
          TextButton(
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: () {
              ref.read(imprimanteProvider.notifier).effacer();
              Navigator.pop(context);
            },
            child: const Text('Désactiver'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('OK'),
        ),
      ],
    );
  }
}

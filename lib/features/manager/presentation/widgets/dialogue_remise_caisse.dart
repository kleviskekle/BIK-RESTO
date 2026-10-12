import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/manager_entities.dart';

final _fmt = DateFormat('HH:mm');

/// Popup temps réel : le manager confirme ou refuse la remise de fonds.
class DialogueRemiseCaisse extends ConsumerStatefulWidget {
  const DialogueRemiseCaisse({
    super.key,
    required this.commande,
    required this.onFermer,
  });

  final CommandeManager commande;
  final VoidCallback onFermer;

  @override
  ConsumerState<DialogueRemiseCaisse> createState() => _DialogueRemiseCaisseState();
}

class _DialogueRemiseCaisseState extends ConsumerState<DialogueRemiseCaisse> {
  bool _chargement = false;

  Future<void> _valider() async {
    setState(() => _chargement = true);
    try {
      await ref.read(managerRepositoryProvider).validerRemiseCaisse(widget.commande.id);
    } on Failure catch (f) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(f.message)));
      return;
    } finally {
      if (mounted) setState(() => _chargement = false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Fonds reçus — commande #${widget.commande.numero ?? '–'}'),
      backgroundColor: const Color(0xFF047857),
    ));
    widget.onFermer();
  }

  Future<void> _refuser() async {
    setState(() => _chargement = true);
    try {
      await ref.read(managerRepositoryProvider).refuserRemiseCaisse(widget.commande.id);
    } on Failure catch (f) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(f.message)));
      return;
    } finally {
      if (mounted) setState(() => _chargement = false);
    }
    if (!mounted) return;
    widget.onFermer();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.commande;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        color: Colors.black54,
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Container(
              decoration: BoxDecoration(
                color: Neon.carteHaute,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFF7C3AED), width: 1.5),
              ),
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Icône
                  const Icon(Icons.savings_outlined, size: 48, color: Color(0xFF7C3AED)),
                  const SizedBox(height: 16),
                  const Text(
                    'Remise de fonds',
                    style: TextStyle(
                        color: Neon.texte, fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${c.serveuse ?? 'Serveuse'} vous remet les fonds de la commande #${c.numero ?? '–'}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Neon.gris, fontSize: 14, height: 1.5),
                  ),
                  const SizedBox(height: 20),
                  // Fiche commande
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Neon.carte,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: const Color(0xFF7C3AED).withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      children: [
                        _Ligne('Commande', '#${c.numero ?? '–'}'),
                        const SizedBox(height: 8),
                        _Ligne('Serveuse', c.serveuse ?? '—'),
                        const SizedBox(height: 8),
                        _Ligne('Heure', _fmt.format(c.creeLe)),
                        const SizedBox(height: 8),
                        _Ligne('Mode', c.modePaiement?.libelle ?? '—'),
                        const Divider(height: 20, thickness: 0.4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'MONTANT',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Neon.gris,
                                  letterSpacing: 0.8),
                            ),
                            Text(
                              Fcfa.formater(c.total),
                              style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Neon.texte),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (_chargement)
                    const SizedBox(
                      height: 48,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF047857),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: _valider,
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text(
                          'Valider la réception des fonds',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Neon.crimson,
                          side: const BorderSide(color: Neon.crimson),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: _refuser,
                        icon: const Icon(Icons.cancel_outlined),
                        label: const Text('Refuser'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ligne extends StatelessWidget {
  const _Ligne(this.label, this.valeur);
  final String label;
  final String valeur;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 12, color: Neon.gris)),
          Text(valeur,
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Neon.texte)),
        ],
      );
}

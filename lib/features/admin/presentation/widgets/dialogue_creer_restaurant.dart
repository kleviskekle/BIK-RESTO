import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/failures.dart';
import '../controllers/admin_providers.dart';

/// Bottom sheet : formulaire de création d'un restaurant (admin uniquement).
Future<void> ouvrirDialogueCreerRestaurant(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _FormulaireCreerRestaurant(),
    );

class _FormulaireCreerRestaurant extends ConsumerStatefulWidget {
  const _FormulaireCreerRestaurant();

  @override
  ConsumerState<_FormulaireCreerRestaurant> createState() =>
      _FormulaireCreerRestaurantState();
}

class _FormulaireCreerRestaurantState
    extends ConsumerState<_FormulaireCreerRestaurant> {
  final _formKey = GlobalKey<FormState>();
  final _nomCtrl       = TextEditingController();
  final _telephoneCtrl = TextEditingController();
  final _adresseCtrl   = TextEditingController();
  bool _envoi = false;

  @override
  void dispose() {
    _nomCtrl.dispose();
    _telephoneCtrl.dispose();
    _adresseCtrl.dispose();
    super.dispose();
  }

  Future<void> _creer() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _envoi = true);
    try {
      await ref.read(actionsAdminProvider).creerRestaurant(
            _nomCtrl.text,
            telephone: _telephoneCtrl.text,
            adresse:   _adresseCtrl.text,
          );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Restaurant « ${_nomCtrl.text} » créé avec succès'),
      ));
    } on Failure catch (f) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottom),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Nouvel établissement',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 20),
            // Nom
            TextFormField(
              controller: _nomCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Nom du restaurant *',
                hintText: 'Ex : LA CAPITALE',
                prefixIcon: Icon(Icons.store_outlined),
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Le nom est obligatoire' : null,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 14),
            // Téléphone
            TextFormField(
              controller: _telephoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Téléphone(s) de contact',
                hintText: 'Ex : 70 00 00 01 / 70 00 00 02',
                prefixIcon: Icon(Icons.phone_outlined),
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 14),
            // Adresse
            TextFormField(
              controller: _adresseCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Adresse / Emplacement',
                hintText: 'Ex : Quartier Hamdallaye, face au marché',
                prefixIcon: Icon(Icons.location_on_outlined),
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _creer(),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _envoi ? null : _creer,
              icon: _envoi
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.add_business_outlined),
              label: const Text('Créer le restaurant',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52)),
            ),
          ],
        ),
      ),
    );
  }
}

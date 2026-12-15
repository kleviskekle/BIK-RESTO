import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../domain/entities/alertes_entities.dart';
import '../controllers/manager_providers.dart';

/// Écran de configuration des alertes automatiques.
class VueAlertes extends ConsumerWidget {
  const VueAlertes({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(seuilsAlertesProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Erreur : $e', style: const TextStyle(color: Neon.crimson))),
      data: (seuils) => _Formulaire(seuils: seuils),
    );
  }
}

class _Formulaire extends ConsumerStatefulWidget {
  const _Formulaire({required this.seuils});
  final SeuilsAlertes seuils;

  @override
  ConsumerState<_Formulaire> createState() => _FormulaireState();
}

class _FormulaireState extends ConsumerState<_Formulaire> {
  late bool _alerteSolde;
  late bool _seuilActif;
  late TextEditingController _ctrl;
  bool _enregistrement = false;

  @override
  void initState() {
    super.initState();
    _alerteSolde = widget.seuils.alerteSoldeNegatif;
    _seuilActif  = widget.seuils.seuilAchatsMensuel > 0;
    _ctrl = TextEditingController(
      text: widget.seuils.seuilAchatsMensuel > 0
          ? '${widget.seuils.seuilAchatsMensuel}'
          : '',
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  int get _seuilValeur {
    if (!_seuilActif) return 0;
    return int.tryParse(_ctrl.text.replaceAll(' ', '')) ?? 0;
  }

  Future<void> _enregistrer() async {
    setState(() => _enregistrement = true);
    await executerAction(
      context,
      ref,
      () => ref.read(actionsManagerProvider).enregistrerSeuils(
            SeuilsAlertes(
              seuilAchatsMensuel: _seuilValeur,
              alerteSoldeNegatif: _alerteSolde,
            ),
          ),
      messageSucces: 'Alertes enregistrées',
    );
    if (mounted) setState(() => _enregistrement = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _SectionCard(
          titre: 'Solde du jour',
          icone: Icons.account_balance_outlined,
          couleur: Neon.cyan,
          enfants: [
            SwitchListTile(
              title: const Text('Alerte si solde négatif'),
              subtitle: const Text(
                  'Notifie quand les achats du jour dépassent le chiffre d\'affaires'),
              value: _alerteSolde,
              onChanged: (v) => setState(() => _alerteSolde = v),
              activeThumbColor: Neon.emeraude,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _SectionCard(
          titre: 'Achats mensuels',
          icone: Icons.shopping_cart_outlined,
          couleur: Neon.ambre,
          enfants: [
            SwitchListTile(
              title: const Text('Activer le seuil d\'achats'),
              subtitle: const Text('Alerte quand les achats du mois dépassent ce montant'),
              value: _seuilActif,
              onChanged: (v) => setState(() {
                _seuilActif = v;
                if (!v) _ctrl.clear();
              }),
              activeThumbColor: Neon.ambre,
            ),
            if (_seuilActif) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _ctrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Seuil (FCFA)',
                    hintText: 'Ex : 500000',
                    suffixText: 'FCFA',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
        const SizedBox(height: 24),
        _InfoCard(),
        const SizedBox(height: 24),
        FilledButton.icon(
          icon: _enregistrement
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.save_outlined),
          label: const Text('Enregistrer'),
          onPressed: _enregistrement ? null : _enregistrer,
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Neon.bordure),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: Neon.gris),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Les alertes sont envoyées à capitalesupermarche@gmail.com via la Edge Function Supabase '
              '(déployée séparément). Configurez d\'abord RESEND_API_KEY dans les secrets Supabase.',
              style: TextStyle(fontSize: 12, color: Neon.gris),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.titre,
    required this.icone,
    required this.couleur,
    required this.enfants,
  });

  final String titre;
  final IconData icone;
  final Color couleur;
  final List<Widget> enfants;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Neon.carteHaute,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: couleur, width: 3)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icone, size: 18, color: couleur),
            const SizedBox(width: 8),
            Text(titre,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: couleur)),
          ]),
          const SizedBox(height: 8),
          ...enfants,
        ],
      ),
    );
  }
}

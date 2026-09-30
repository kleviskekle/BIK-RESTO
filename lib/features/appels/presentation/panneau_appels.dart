import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/errors/failures.dart';
import '../../../core/notifications/alerte_systeme.dart';
import '../../auth/domain/entities/role_employe.dart';
import '../../auth/presentation/controllers/session_controller.dart';
import '../domain/appels.dart';
import 'appels_providers.dart';

final _heure = DateFormat('HH:mm');

final _annuaireProvider = FutureProvider.autoDispose<List<MembreAppel>>(
  (ref) => ref.watch(appelsRepositoryProvider).annuaire(),
);

/// Ouvre « Appels & Équipes » (accessible à tous les rôles).
/// Affiche un rappel discret si la superposition n'est pas accordée.
Future<void> ouvrirAppels(BuildContext context, WidgetRef ref) async {
  // Vérification discrète de la permission superposition (alertes en arrière-plan).
  final systeme = ref.read(alerteSystemeProvider);
  final perms = await systeme.permissions();
  if (context.mounted && perms != null && !perms.superposition) {
    final continuer = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogueSuperpositionAppels(systeme: systeme),
    );
    if (continuer != true || !context.mounted) return;
  }
  if (!context.mounted) return;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const FractionallySizedBox(heightFactor: 0.92, child: PanneauAppels()),
  );
}

class PanneauAppels extends ConsumerStatefulWidget {
  const PanneauAppels({super.key});

  @override
  ConsumerState<PanneauAppels> createState() => _PanneauAppelsState();
}

class _PanneauAppelsState extends ConsumerState<PanneauAppels> {
  final _message = TextEditingController();

  /// Anti-spam : secondes restantes avant de pouvoir rappeler chaque destinataire.
  final _restant = <String, int>{};
  Timer? _horloge;

  @override
  void initState() {
    super.initState();
    // Décompte du délai anti-spam ; à 0 le bouton « Appeler » est réactivé.
    _horloge = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _restant.isEmpty) return;
      setState(() {
        _restant.updateAll((_, s) => s - 1);
        _restant.removeWhere((_, s) => s <= 0);
      });
    });
  }

  @override
  void dispose() {
    _horloge?.cancel();
    _message.dispose();
    super.dispose();
  }

  int _secondesRestantes(String id) => _restant[id] ?? 0;

  Future<void> _appeler(MembreAppel m) async {
    final messager = ScaffoldMessenger.of(context);
    final texte = _message.text.trim().isEmpty ? 'On t’appelle !' : _message.text.trim();
    setState(() => _restant[m.id] = delaiEntreAppels.inSeconds);
    try {
      await ref.read(appelsProvider.notifier).envoyer(m.id, texte);
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('🔔 Appel envoyé à ${m.nom}')));
    } on Failure catch (f) {
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(f.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final role = session is EmployeConnecte ? session.employe.role : RoleEmploye.inconnu;
    final annuaire = ref.watch(_annuaireProvider);
    final envoyes = ref.watch(appelsProvider).valueOrNull?.envoyes ?? const <Appel>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text('Appels & Équipes', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('Choisissez un message, puis appelez un collègue.',
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey('message-appel'),
          controller: _message,
          maxLength: 200,
          decoration: const InputDecoration(
            labelText: 'Message',
            hintText: 'On t’appelle !',
            prefixIcon: Icon(Icons.chat_bubble_outline),
            counterText: '',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in suggestionsAppel(role))
              ActionChip(
                label: Text(s),
                onPressed: () => setState(() => _message.text = s),
              ),
          ],
        ),
        const SizedBox(height: 18),
        annuaire.when(
          loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Text('$e'),
          data: (membres) {
            final parCategorie = <CategorieAppel, List<MembreAppel>>{};
            for (final m in membres) {
              parCategorie.putIfAbsent(CategorieAppel.pour(m.role), () => []).add(m);
            }
            if (membres.isEmpty) return const Text('Aucun autre membre dans l’établissement.');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final cat in CategorieAppel.values)
                  if (parCategorie[cat] != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 6),
                      child: Text('${cat.emoji}  ${cat.libelle}',
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    for (final m in (parCategorie[cat]!..sort((a, b) {
                      // En service d'abord
                      if (a.enService != b.enService) return a.enService ? -1 : 1;
                      return a.nom.compareTo(b.nom);
                    })))
                      _LigneMembre(
                        membre: m,
                        secondes: _secondesRestantes(m.id),
                        onAppeler: () => _appeler(m),
                      ),
                  ],
              ],
            );
          },
        ),
        if (envoyes.isNotEmpty) ...[
          const Divider(height: 32),
          Text('Mes appels envoyés', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final a in envoyes.take(10))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(a.vu ? Icons.done_all : Icons.schedule,
                  color: a.vu ? const Color(0xFF10B981) : theme.colorScheme.onSurfaceVariant),
              title: Text('${a.correspondantNom} · « ${a.message} »', maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(a.vu
                  ? 'Vu à ${_heure.format(a.vuLe!)} ✓'
                  : 'Envoyé à ${_heure.format(a.creeLe)} · en attente'),
            ),
        ],
      ],
    );
  }
}

class _LigneMembre extends StatelessWidget {
  const _LigneMembre({required this.membre, required this.secondes, required this.onAppeler});

  final MembreAppel membre;
  final int secondes;
  final VoidCallback onAppeler;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: couleurs.primaryContainer,
                  foregroundColor: couleurs.onPrimaryContainer,
                  child: Text(membre.nom.isEmpty ? '?' : membre.nom[0].toUpperCase()),
                ),
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: membre.enService ? const Color(0xFF10B981) : couleurs.outline,
                      border: Border.all(color: couleurs.surface, width: 2),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(membre.nom, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    '${membre.role.libelle} · ${membre.enService ? 'en service' : 'hors service'}',
                    style: TextStyle(fontSize: 12, color: couleurs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            FilledButton.tonal(
              key: ValueKey('appeler-${membre.id}'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              onPressed: secondes > 0 ? null : onAppeler,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(secondes > 0 ? '${secondes}s' : '🔔'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Dialogue superposition (appels)
// ---------------------------------------------------------------------------

class _DialogueSuperpositionAppels extends StatefulWidget {
  const _DialogueSuperpositionAppels({required this.systeme});
  final AlerteSysteme systeme;

  @override
  State<_DialogueSuperpositionAppels> createState() => _DialogueSuperpositionAppelsState();
}

class _DialogueSuperpositionAppelsState extends State<_DialogueSuperpositionAppels> {
  bool _accordee = false;
  late final AppLifecycleListener _cycle;

  @override
  void initState() {
    super.initState();
    _cycle = AppLifecycleListener(onResume: _relire);
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  Future<void> _relire() async {
    final p = await widget.systeme.permissions();
    if (!mounted) return;
    setState(() => _accordee = p?.superposition ?? false);
    if (_accordee) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final couleur = Theme.of(context).colorScheme.primary;
    return AlertDialog(
      icon: const Icon(Icons.layers_outlined, size: 36),
      title: const Text('Autorisation requise'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Pour recevoir les appels d'équipe même quand une autre "
              "application est ouverte, activez la superposition d'écran.",
            ),
            const SizedBox(height: 12),
            // Étapes Android 12+ (paramètres restreints)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: couleur.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: couleur.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.info_outline, size: 14, color: couleur),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Si le bouton ci-dessous ne répond pas :',
                        style: TextStyle(
                            color: couleur,
                            fontSize: 12,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  const _EtapeGuide(numero: '1', texte: 'Paramètres Android → Applications → BIK Resto'),
                  const _EtapeGuide(numero: '2', texte: 'Appuyez sur ⋮ (trois points) → « Autoriser les paramètres restreints »'),
                  const _EtapeGuide(numero: '3', texte: 'Revenez ici et appuyez sur « Activer »'),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Continuer sans'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.settings_outlined, size: 18),
          label: const Text('Activer'),
          onPressed: () => widget.systeme.ouvrirReglage(ReglageAlerte.superposition),
        ),
      ],
    );
  }
}

class _EtapeGuide extends StatelessWidget {
  const _EtapeGuide({required this.numero, required this.texte});
  final String numero;
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Text(numero,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.primary)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(texte, style: const TextStyle(fontSize: 11))),
        ]),
      );
}

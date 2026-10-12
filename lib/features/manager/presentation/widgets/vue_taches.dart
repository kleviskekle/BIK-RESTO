import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/executer_action.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../../taches/domain/tache_programmee.dart';
import '../../../taches/presentation/taches_providers.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../controllers/manager_providers.dart';

/// Onglet « Tâches programmées » : création multi-jours et suivi en temps réel.
class VueTaches extends ConsumerWidget {
  const VueTaches({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(synchroTachesManagerProvider);
    final asyncTaches = ref.watch(tachesManagerProvider);
    final asyncPersonnel = ref.watch(personnelProvider);

    final serveuses = asyncPersonnel.valueOrNull
            ?.where((m) =>
                m.actif &&
                (m.role == RoleEmploye.serveuse || m.role == RoleEmploye.brochettier))
            .toList() ??
        [];

    return asyncTaches.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) =>
          Center(child: Text('Erreur : $e', style: const TextStyle(color: Neon.crimson))),
      data: (taches) => _ContenuTaches(taches: taches, serveuses: serveuses),
    );
  }
}

class _ContenuTaches extends ConsumerStatefulWidget {
  const _ContenuTaches({required this.taches, required this.serveuses});

  final List<TacheProgrammee> taches;
  final List<MembrePersonnel> serveuses;

  @override
  ConsumerState<_ContenuTaches> createState() => _ContenuTachesState();
}

class _ContenuTachesState extends ConsumerState<_ContenuTaches> {
  bool _formulaireOuvert = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _BarreActions(
          formulaireOuvert: _formulaireOuvert,
          onToggle: () => setState(() => _formulaireOuvert = !_formulaireOuvert),
        ),
        if (_formulaireOuvert)
          _FormulaireCreation(
            serveuses: widget.serveuses,
            onCree: () => setState(() => _formulaireOuvert = false),
          ),
        Expanded(child: _ListeTaches(taches: widget.taches, serveuses: widget.serveuses)),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Barre d'actions
// ─────────────────────────────────────────────────────────────────────────────

class _BarreActions extends StatelessWidget {
  const _BarreActions({required this.formulaireOuvert, required this.onToggle});

  final bool formulaireOuvert;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          Text(
            "Tâches programmées",
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: onToggle,
            icon: Icon(formulaireOuvert ? Icons.close : Icons.add),
            label: Text(formulaireOuvert ? 'Annuler' : 'Nouvelle tâche'),
            style: FilledButton.styleFrom(
              backgroundColor: formulaireOuvert ? Neon.gris : Neon.emeraude,
              foregroundColor: Colors.black,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Formulaire de création
// ─────────────────────────────────────────────────────────────────────────────

class _FormulaireCreation extends ConsumerStatefulWidget {
  const _FormulaireCreation({required this.serveuses, required this.onCree});

  final List<MembrePersonnel> serveuses;
  final VoidCallback onCree;

  @override
  ConsumerState<_FormulaireCreation> createState() => _FormulaireCreationState();
}

const _raccourcis = [
  ('🌸', 'Arrosage des fleurs'),
  ('🚽', 'Nettoyage des sanitaires'),
  ('🧹', 'Balayage'),
  ('🍽️', 'Mise en place'),
  ('🪣', 'Nettoyage salle'),
  ('📦', 'Rangement stock'),
];

class _FormulaireCreationState extends ConsumerState<_FormulaireCreation> {
  final _ctrl = TextEditingController();
  MembrePersonnel? _serveuse;
  DateTime _dateHeure = DateTime.now().add(const Duration(hours: 1));
  RecurrenceTache _recurrence = RecurrenceTache.none;
  bool _envoi = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _choisirDateHeure() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _dateHeure,
      firstDate: DateTime.now().subtract(const Duration(minutes: 5)),
      lastDate: DateTime.now().add(const Duration(days: 366)),
      helpText: 'Date de la tâche',
    );
    if (date == null || !mounted) return;
    final heure = await showTimePicker(
      // ignore: use_build_context_synchronously
      context: context,
      initialTime: TimeOfDay.fromDateTime(_dateHeure),
      helpText: 'Heure de déclenchement',
    );
    if (heure == null || !mounted) return;
    setState(() {
      _dateHeure =
          DateTime(date.year, date.month, date.day, heure.hour, heure.minute);
    });
  }

  String _formatDateHeure() {
    final d = _dateHeure;
    const jours = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
    const mois = [
      'jan.', 'fév.', 'mar.', 'avr.', 'mai', 'juin',
      'juil.', 'août', 'sep.', 'oct.', 'nov.', 'déc.',
    ];
    final jour = jours[d.weekday - 1];
    final m = mois[d.month - 1];
    final h = d.hour.toString().padLeft(2, '0');
    final min = d.minute.toString().padLeft(2, '0');
    return '$jour ${d.day} $m à $h:$min';
  }

  Future<void> _creer() async {
    final titre = _ctrl.text.trim();
    if (titre.isEmpty || _envoi) return;
    setState(() => _envoi = true);
    final ok = await executerAction(
      context,
      ref,
      () => ref.read(actionsTachesProvider).creerTache(
            title: titre,
            assignedToUserId: _serveuse?.id,
            executionTime: _dateHeure,
            recurrence: _recurrence.code,
          ),
    );
    if (!mounted) return;
    setState(() => _envoi = false);
    if (ok) widget.onCree();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: Neon.carteHaute,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Neon.bordure),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Raccourcis titre
            const Text('Raccourcis',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Neon.gris,
                    letterSpacing: 0.8)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (emoji, label) in _raccourcis)
                  ActionChip(
                    label: Text('$emoji $label', style: const TextStyle(fontSize: 12)),
                    onPressed: () => setState(() => _ctrl.text = '$emoji $label'),
                    backgroundColor: Neon.carte,
                    side: const BorderSide(color: Neon.bordure),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            // Titre libre
            TextField(
              controller: _ctrl,
              decoration: const InputDecoration(
                labelText: 'Titre de la tâche',
                hintText: 'Ex : Vérification du frigo',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 14),
            // Serveuse assignée
            DropdownButtonFormField<MembrePersonnel?>(
              value: _serveuse, // ignore: deprecated_member_use
              decoration: const InputDecoration(
                labelText: 'Assignée à',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text("Toute l'équipe")),
                for (final s in widget.serveuses)
                  DropdownMenuItem(value: s, child: Text(s.nom)),
              ],
              onChanged: (v) => setState(() => _serveuse = v),
            ),
            const SizedBox(height: 14),
            // Date et heure de déclenchement
            Row(
              children: [
                const Icon(Icons.event, color: Neon.cyan, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _formatDateHeure(),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: _choisirDateHeure,
                  child: const Text('Modifier'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Récurrence
            DropdownButtonFormField<RecurrenceTache>(
              value: _recurrence, // ignore: deprecated_member_use
              decoration: const InputDecoration(
                labelText: 'Récurrence',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.repeat),
              ),
              items: RecurrenceTache.values
                  .map((r) => DropdownMenuItem(value: r, child: Text(r.libelle)))
                  .toList(),
              onChanged: (v) =>
                  setState(() => _recurrence = v ?? RecurrenceTache.none),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Neon.emeraude,
                  foregroundColor: Colors.black,
                  textStyle:
                      const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: _envoi ? null : _creer,
                child: const Text('Programmer la tâche'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Liste des tâches
// ─────────────────────────────────────────────────────────────────────────────

class _ListeTaches extends ConsumerWidget {
  const _ListeTaches({required this.taches, required this.serveuses});

  final List<TacheProgrammee> taches;
  final List<MembrePersonnel> serveuses;

  String _nomServeuse(String? id) {
    if (id == null) return "Toute l'équipe";
    return serveuses.firstWhere((s) => s.id == id, orElse: () => _fantome(id)).nom;
  }

  MembrePersonnel _fantome(String id) => MembrePersonnel(
        id: id,
        nom: 'Inconnu',
        role: RoleEmploye.serveuse,
        poste: null,
        actif: false,
        enServiceDepuis: null,
        caisseOuverte: false,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (taches.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.task_alt, size: 48, color: Neon.gris),
              SizedBox(height: 12),
              Text(
                'Aucune tâche programmée',
                style: TextStyle(color: Neon.gris, fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: taches.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final t = taches[i];
        return _CarteTache(
          tache: t,
          nomServeuse: _nomServeuse(t.assignedToUserId),
          onSupprimer: t.status == StatutTache.pending
              ? () => executerAction(
                    context,
                    ref,
                    () => ref.read(actionsTachesProvider).supprimerTache(t.id),
                  )
              : null,
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Carte d'une tâche (vue manager)
// ─────────────────────────────────────────────────────────────────────────────

class _CarteTache extends StatelessWidget {
  const _CarteTache({required this.tache, required this.nomServeuse, this.onSupprimer});

  final TacheProgrammee tache;
  final String nomServeuse;
  final VoidCallback? onSupprimer;

  Color get _couleurStatut => switch (tache.status) {
        StatutTache.pending => Neon.ambre,
        StatutTache.started => Neon.cyan,
        StatutTache.completed => Neon.emeraude,
      };

  String _formatDateHeure(BuildContext context) {
    final d = tache.executionTime;
    final now = DateTime.now();
    final estAujourdhui =
        d.year == now.year && d.month == now.month && d.day == now.day;
    if (estAujourdhui) {
      return TimeOfDay.fromDateTime(d).format(context);
    }
    const mois = [
      'jan.', 'fév.', 'mar.', 'avr.', 'mai', 'juin',
      'juil.', 'août', 'sep.', 'oct.', 'nov.', 'déc.',
    ];
    final h = d.hour.toString().padLeft(2, '0');
    final min = d.minute.toString().padLeft(2, '0');
    return '${d.day} ${mois[d.month - 1]} à $h:$min';
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Neon.carte,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: _couleurStatut.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 44,
              decoration: BoxDecoration(
                color: _couleurStatut,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tache.title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.schedule, size: 13, color: Neon.gris),
                      const SizedBox(width: 4),
                      Text(_formatDateHeure(context),
                          style: const TextStyle(color: Neon.gris, fontSize: 12)),
                      const SizedBox(width: 10),
                      const Icon(Icons.person_outline, size: 13, color: Neon.gris),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(nomServeuse,
                            style: const TextStyle(color: Neon.gris, fontSize: 12),
                            overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  if (tache.recurrence.recurrente)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        children: [
                          const Icon(Icons.repeat, size: 12, color: Neon.cyan),
                          const SizedBox(width: 4),
                          Text(
                            tache.recurrence.libelle,
                            style: const TextStyle(color: Neon.cyan, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _couleurStatut.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: _couleurStatut.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    tache.status.libelle,
                    style: TextStyle(
                        color: _couleurStatut,
                        fontSize: 11,
                        fontWeight: FontWeight.w700),
                  ),
                ),
                if (onSupprimer != null) ...[
                  const SizedBox(height: 4),
                  GestureDetector(
                    onTap: onSupprimer,
                    child: const Icon(Icons.delete_outline,
                        size: 18, color: Neon.crimson),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

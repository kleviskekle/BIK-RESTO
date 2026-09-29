import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

import '../../../../core/notifications/alerte_systeme.dart';
import '../../../../core/notifications/alertes_sonores.dart';
import '../../../../shared/widgets/compteur_file.dart';
import '../../domain/entities/commande_cuisine.dart';

final _heure = DateFormat('HH:mm');

/// Accusé de réception obligatoire : plein écran bloquant dès qu'une commande
/// arrive au poste. « Accepter la commande » passe ses articles en préparation
/// et libère l'écran (commande suivante s'il y en a). Sonnerie et vibration
/// tournent en boucle jusqu'à l'appui sur ce bouton.
class AccuseReception extends ConsumerStatefulWidget {
  const AccuseReception({
    super.key,
    required this.aAccepter,
    required this.postes,
    required this.onAccepter,
  });

  /// Commandes reçues non acceptées, la plus ancienne d'abord.
  final List<CommandeCuisine> aAccepter;
  final Set<String> postes;
  /// Retourne true si la commande a bien été acceptée.
  final Future<bool> Function(CommandeCuisine) onAccepter;

  @override
  ConsumerState<AccuseReception> createState() => _AccuseReceptionState();
}

class _AccuseReceptionState extends ConsumerState<AccuseReception> {
  late final AlertesSonores _sons;
  late final AlerteSysteme _systeme;

  /// Commandes acceptées depuis l'apparition de l'écran (en cours d'envoi ou
  /// enregistrées) : retirées de la file sans attendre le serveur.
  final _acceptees = <String>{};

  /// File restante, la plus ancienne d'abord (commande affichée en tête).
  List<CommandeCuisine> get _file => [
        for (final c in widget.aAccepter)
          if (!_acceptees.contains(c.id)) c,
      ];

  @override
  void initState() {
    super.initState();
    _sons = ref.read(alertesSonoresProvider);
    _systeme = ref.read(alerteSystemeProvider);
    _synchroniserAlerte();
  }

  @override
  void didUpdateWidget(AccuseReception ancien) {
    super.didUpdateWidget(ancien);
    // Nouvelle commande arrivée entre-temps : l'alerte (re)part.
    _synchroniserAlerte();
  }

  @override
  void dispose() {
    // Écran fermé autrement (déconnexion, changement de poste...) : pas de son fantôme.
    _sons.arreterAlerte(this);
    _systeme.finAlerte();
    super.dispose();
  }

  /// Sonnerie + vibration en boucle, sans interruption, tant qu'il reste au
  /// moins une commande à accepter ; arrêt dès que la file est vide.
  void _synchroniserAlerte() {
    if (_file.isEmpty) {
      _sons.arreterAlerte(this);
      _systeme.finAlerte(); // notification système retirée, fin de l'affichage sur écran verrouillé
    } else {
      _sons.demarrerAlerteContinue(this, SonAlerte.clocheCuisine);
    }
  }

  Future<void> _accepter(CommandeCuisine c) async {
    // Commande suivante affichée tout de suite (alerte coupée immédiatement
    // si c'était la dernière), avant la réponse du serveur.
    setState(() => _acceptees.add(c.id));
    _synchroniserAlerte();
    var ok = false;
    try {
      ok = await widget.onAccepter(c);
    } finally {
      if (mounted && !ok) {
        // Refus du serveur : la commande revient dans la file, l'alerte reprend.
        setState(() => _acceptees.remove(c.id));
        _synchroniserAlerte();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final file = _file;
    if (file.isEmpty) {
      // Dernière commande acceptée : l'écran de travail revient dès la mise à jour.
      return Material(color: couleurs.surface, child: const Center(child: CircularProgressIndicator()));
    }
    final c = file.first;
    final lignes = c.lignesDuPoste(widget.postes);

    return Material(
      color: couleurs.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                Icon(Icons.notifications_active, size: 64, color: couleurs.primary),
                const SizedBox(height: 8),
                Text(
                  'Nouvelle commande',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                CompteurFile(
                  position: _acceptees.length + 1,
                  total: _acceptees.length + file.length,
                  enAttente: file.length,
                  couleur: couleurs.primary,
                  libelleAttente: 'à accepter',
                ),
                const SizedBox(height: 16),
                Card(
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: couleurs.primary, width: 3),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 16,
                          children: [
                            Text(
                              c.numero == null ? 'Commande' : 'N°${c.numero}',
                              style: theme.textTheme.displaySmall?.copyWith(
                                fontWeight: FontWeight.w900,
                                color: couleurs.primary,
                              ),
                            ),
                            Text(
                              c.type == TypeCommande.surPlace ? 'Sur place' : 'À emporter',
                              style: theme.textTheme.headlineSmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.person_outline, color: couleurs.onSurfaceVariant),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text('Émise par ${c.emetteur}', style: theme.textTheme.titleMedium),
                            ),
                            Text('reçue à ${_heure.format(c.creeLe)}', style: theme.textTheme.bodyMedium),
                          ],
                        ),
                        const Divider(height: 28),
                        for (final l in lignes)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 64,
                                  child: Text(
                                    '${l.quantite}×',
                                    style: theme.textTheme.headlineMedium?.copyWith(
                                      fontWeight: FontWeight.w900,
                                      color: couleurs.primary,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    l.produit,
                                    style:
                                        theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(68),
                    textStyle: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                  ),
                  onPressed: () => _accepter(c),
                  icon: const Icon(Icons.check_circle, size: 30),
                  label: const Text('Accepter la commande'),
                ),
                const SizedBox(height: 10),
                Text(
                  file.length > 1
                      ? 'La commande passe en préparation, puis la suivante s’affiche.'
                      : 'La commande passe en préparation. L’écran se libère ensuite.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: couleurs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

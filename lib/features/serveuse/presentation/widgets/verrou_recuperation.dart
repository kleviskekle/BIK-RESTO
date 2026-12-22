import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

import '../../../../core/utils/fcfa.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/notifications/alerte_systeme.dart';
import '../../../../core/notifications/alertes_sonores.dart';
import '../../../../core/errors/failures.dart';
import '../../../../shared/widgets/compteur_file.dart';
import '../../../../shared/widgets/glisser_pour_confirmer.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/commande.dart';
import '../controllers/prise_commande_providers.dart';

/// Écran de verrouillage plein écran : une commande de la serveuse est prête.
/// La prise de commande reste bloquée jusqu'à ce qu'elle glisse pour confirmer
/// avoir récupéré le plat en cuisine (statut « récupérée », horodaté).
class VerrouRecuperation extends ConsumerStatefulWidget {
  const VerrouRecuperation({super.key, required this.aRecuperer});

  /// Commandes prêtes, la plus ancienne d'abord (affichée en premier).
  final List<CommandeResume> aRecuperer;

  @override
  ConsumerState<VerrouRecuperation> createState() => _VerrouRecuperationState();
}

class _VerrouRecuperationState extends ConsumerState<VerrouRecuperation> {
  String? _erreur;

  /// Mode de paiement des fonds reçus au moment de la remise (espèces par défaut).
  ModePaiement _mode = ModePaiement.espece;
  late final Timer _horloge;
  late final AlertesSonores _sons;
  late final AlerteSysteme _systeme;

  /// Admin qui prend lui-même une commande : l'écran de récupération reste
  /// (pour encaisser au retrait) mais sans sonnerie ni vibration. Le gérant
  /// entend le bip pour les commandes qu'il a prises lui-même, comme la
  /// serveuse pour les siennes (les plats des serveuses ne sonnent jamais
  /// chez lui : ce verrou ne montre que ses propres commandes).
  late final bool _silencieux;

  /// Commandes validées par glissement depuis l'apparition du verrou (en cours
  /// d'envoi ou déjà enregistrées) : retirées de la file sans attendre le serveur.
  final _validees = <String>{};

  /// File restante, la plus ancienne d'abord (commande affichée en tête).
  List<CommandeResume> get _file => [
        for (final c in widget.aRecuperer)
          if (!_validees.contains(c.id)) c,
      ];

  @override
  void initState() {
    super.initState();
    // Rafraîchit « prête depuis X min ».
    _horloge = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    _sons = ref.read(alertesSonoresProvider);
    _systeme = ref.read(alerteSystemeProvider);
    final session = ref.read(sessionControllerProvider).valueOrNull;
    final role = session is EmployeConnecte ? session.employe.role : null;
    _silencieux = role == RoleEmploye.admin;
    _synchroniserAlerte();
  }

  @override
  void didUpdateWidget(VerrouRecuperation ancien) {
    super.didUpdateWidget(ancien);
    // Nouvelle commande prête arrivée entre-temps : l'alerte (re)part.
    _synchroniserAlerte();
  }

  @override
  void dispose() {
    _horloge.cancel();
    // Verrou fermé autrement (déconnexion...) : pas de son fantôme.
    _sons.arreterAlerte(this);
    _systeme.finAlerte();
    super.dispose();
  }

  /// Sonnerie + vibration en boucle, sans interruption, tant qu'il reste au
  /// moins une commande dans la file ; arrêt dès qu'elle est vide.
  void _synchroniserAlerte() {
    if (_file.isEmpty) {
      _sons.arreterAlerte(this);
      _systeme.finAlerte(); // notification système retirée, fin de l'affichage sur écran verrouillé
    } else if (!_silencieux) {
      _sons.demarrerAlerteContinue(this, SonAlerte.carillonPret);
    }
  }

  Future<void> _confirmer(CommandeResume c) async {
    // Glissement validé : commande suivante affichée tout de suite
    // (alerte coupée immédiatement si c'était la dernière).
    setState(() {
      _validees.add(c.id);
      _erreur = null;
    });
    _synchroniserAlerte();
    try {
      await ref.read(commandeRepositoryProvider).confirmerRecuperation(c.id, _mode);
      ref.invalidate(mesCommandesProvider);
    } on SessionExpireeFailure {
      await ref.read(sessionControllerProvider.notifier).deconnecter();
    } on Failure catch (f) {
      if (mounted) {
        // Refus du serveur : la commande revient dans la file, l'alerte reprend.
        setState(() {
          _validees.remove(c.id);
          _erreur = 'N°${c.numero ?? ''} : ${f.message}';
        });
        _synchroniserAlerte();
      }
      ref.invalidate(mesCommandesProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const vert = Color(0xFF15803D);
    final file = _file;
    if (file.isEmpty) {
      // Dernière commande validée : l'écran se libère dès la réponse du serveur.
      return const Material(child: Center(child: CircularProgressIndicator()));
    }
    final c = file.first;
    // À emporter : encaissé au retrait ; Sur place : argent récupéré plus tard à table.
    final emporter = c.type != TypeCommande.surPlace;
    final minutes = DateTime.now().difference(c.preteLe ?? c.creeLe).inMinutes.clamp(0, 999);

    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(20),
              children: [
                const Icon(Icons.room_service, size: 64, color: vert),
                const SizedBox(height: 8),
                Text(
                  'Commande prête à récupérer',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                CompteurFile(
                  position: _validees.length + 1,
                  total: _validees.length + file.length,
                  enAttente: file.length,
                  couleur: vert,
                ),
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: const BorderSide(color: vert, width: 3),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          children: [
                            Text(
                              c.numero == null ? 'Commande' : 'N°${c.numero}',
                              style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w900),
                            ),
                            Text(
                              c.type == TypeCommande.surPlace ? 'Sur place' : 'À emporter',
                              style: theme.textTheme.titleLarge,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Icons.timer_outlined, size: 18, color: theme.colorScheme.onSurfaceVariant),
                            const SizedBox(width: 6),
                            Text(
                              minutes == 0 ? 'Prête à l’instant' : 'Prête depuis $minutes min',
                              style: theme.textTheme.titleSmall,
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        for (final (quantite, produit) in c.lignes)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 44,
                                  child: Text(
                                    '$quantite×',
                                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                                  ),
                                ),
                                Expanded(child: Text(produit, style: theme.textTheme.titleLarge)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (emporter) ...[
                  // À emporter : le client paie en prenant sa commande
                  Row(
                    children: [
                      Expanded(child: Text('À encaisser', style: theme.textTheme.titleMedium)),
                      Text(
                        Fcfa.formater(c.total),
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ModePaiement>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                          value: ModePaiement.espece,
                          icon: Icon(Icons.payments_outlined),
                          label: Text('Espèces')),
                      ButtonSegment(
                          value: ModePaiement.mobileMoney,
                          icon: Icon(Icons.phone_android),
                          label: Text('Mobile Money')),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (s) => setState(() => _mode = s.first),
                  ),
                ] else
                  // Sur place : servie à table, argent récupéré après le repas
                  Container(
                    key: const ValueKey('paiement-a-table'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.table_restaurant_outlined),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Sur place · ${Fcfa.formater(c.total)}\nPaiement à table : « Récupérer l’argent 💰 » '
                            'dans Mes commandes, une fois le repas terminé.',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                GlisserPourConfirmer(
                  key: ValueKey(c.id), // repart de zéro pour la commande suivante
                  texte: 'Glisser pour confirmer la récupération',
                  couleur: vert,
                  onConfirme: () => _confirmer(c),
                ),
                if (_erreur != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _erreur!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w600),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  emporter
                      ? 'Le glissement confirme la récupération et l’encaissement '
                          '(${_mode.libelle.toLowerCase()}). La prise de commande reprend aussitôt.'
                      : 'Le glissement confirme la récupération : servez la table. '
                          'La prise de commande reprend aussitôt.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

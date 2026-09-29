import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/config/app_constants.dart';
import '../../../../core/errors/failures.dart';
import '../../../auth/domain/entities/role_employe.dart';
import '../../../auth/domain/usecases/connexion_par_telephone.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../controllers/manager_providers.dart';

final _heure = DateFormat('HH:mm');

/// « 70000001 » -> « 70 00 00 01 » (lecture plus facile).
String formaterTelephone(String? tel) {
  if (tel == null || tel.isEmpty) return '';
  final groupes = <String>[];
  for (var i = tel.length; i > 0; i -= 2) {
    groupes.insert(0, tel.substring(i - 2 < 0 ? 0 : i - 2, i));
  }
  return groupes.join(' ');
}

/// Gestion des utilisateurs (manager, admin) : comptes de l'établissement,
/// création, modification, réinitialisation du PIN, désactivation.
class VuePersonnel extends ConsumerWidget {
  const VuePersonnel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final personnel = ref.watch(personnelProvider);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final roleConnecte = session is EmployeConnecte ? session.employe.role : RoleEmploye.inconnu;
    final roles = RoleEmploye.attribuablesPar(roleConnecte);

    return RefreshIndicator(
      onRefresh: () => ref.refresh(personnelProvider.future),
      child: personnel.when(
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [
          Padding(padding: const EdgeInsets.all(32), child: Text('$e', textAlign: TextAlign.center)),
        ]),
        data: (liste) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _EnTete(
              total: liste.length,
              actifs: liste.where((m) => m.actif).length,
              onNouveau: roles.isEmpty ? null : () => ouvrirFormulaireUtilisateur(context, roles: roles),
            ),
            const SizedBox(height: 12),
            for (final m in liste) ...[
              _CarteMembre(m, roles: roles),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _EnTete extends StatelessWidget {
  const _EnTete({required this.total, required this.actifs, required this.onNouveau});

  final int total;
  final int actifs;
  final VoidCallback? onNouveau;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Gestion des utilisateurs', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text(
              '$total compte${total > 1 ? 's' : ''} · $actifs actif${actifs > 1 ? 's' : ''}',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        if (onNouveau != null)
          FilledButton.icon(
            onPressed: onNouveau,
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Nouvel employé'),
          ),
      ],
    );
  }
}

enum _Action { modifier, pin, desactiver, reactiver }

class _CarteMembre extends ConsumerWidget {
  const _CarteMembre(this.m, {required this.roles});

  final MembrePersonnel m;
  final List<RoleEmploye> roles;

  static String _poste(String? poste) => switch (poste) {
        'cuisine' => 'reçoit : Fast-Food',
        'bar' => 'reçoit : Bar',
        'glacier' => 'reçoit : Glacier',
        'grill' => 'reçoit : Brochettes',
        _ => '',
      };

  Future<void> _agir(BuildContext context, WidgetRef ref, _Action action) async {
    switch (action) {
      case _Action.modifier:
        await ouvrirFormulaireUtilisateur(context, roles: roles, membre: m);
      case _Action.pin:
        await showDialog<void>(context: context, builder: (_) => _DialogueNouveauPin(membre: m));
      case _Action.desactiver:
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Désactiver ${m.nom} ?'),
            content: const Text(
              'L’employé est déconnecté immédiatement et ne peut plus se connecter. '
              'Son historique (commandes, caisses) est conservé. Vous pourrez réactiver le compte.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Désactiver'),
              ),
            ],
          ),
        );
        if (ok == true && context.mounted) {
          await _executer(context, () => ref.read(actionsManagerProvider).definirActif(m, false),
              '${m.nom} est désactivé.');
        }
      case _Action.reactiver:
        await _executer(context, () => ref.read(actionsManagerProvider).definirActif(m, true), '${m.nom} est réactivé.');
    }
  }

  static Future<void> _executer(BuildContext context, Future<void> Function() action, String succes) async {
    final messager = ScaffoldMessenger.of(context);
    try {
      await action();
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(succes)));
    } on Failure catch (f) {
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(f.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final initiales = m.nom.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).take(2).map((s) => s[0].toUpperCase()).join();
    final details = [m.role.libelle, if (m.poste != null && _poste(m.poste).isNotEmpty) _poste(m.poste)].join(' · ');

    final (icone, statut, couleur) = !m.actif
        ? (Icons.block, 'Désactivé', couleurs.error)
        : m.enService
            ? (Icons.circle, 'En service depuis ${_heure.format(m.enServiceDepuis!)}', Neon.emeraude)
            : (Icons.circle_outlined, 'Hors service', couleurs.outline);

    return Opacity(
      opacity: m.actif ? 1 : 0.6,
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
          leading: CircleAvatar(
            backgroundColor: couleurs.primaryContainer,
            foregroundColor: couleurs.onPrimaryContainer,
            child: Text(initiales),
          ),
          title: Text(m.nom, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(details),
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(Icons.phone_outlined, size: 13, color: couleurs.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Flexible(
                    child: m.telephone == null
                        ? Text(
                            'Aucun numéro : connexion impossible',
                            style: theme.textTheme.bodySmall?.copyWith(color: Neon.ambre),
                            overflow: TextOverflow.ellipsis,
                          )
                        : Text(
                            telephoneValide(m.telephone!)
                                ? formaterTelephone(m.telephone)
                                : '${formaterTelephone(m.telephone)} · à corriger (8 chiffres)',
                            style: telephoneValide(m.telephone!)
                                ? theme.textTheme.bodySmall
                                : theme.textTheme.bodySmall?.copyWith(color: Neon.ambre),
                            overflow: TextOverflow.ellipsis,
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Wrap(
                spacing: 12,
                runSpacing: 2,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icone, size: 12, color: couleur),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(statut, style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  if (m.caisseOuverte)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.point_of_sale, size: 12),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text('Caisse ouverte', style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
          trailing: m.modifiable
              ? PopupMenuButton<_Action>(
                  tooltip: 'Actions',
                  onSelected: (a) => _agir(context, ref, a),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: _Action.modifier,
                      child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Modifier')),
                    ),
                    const PopupMenuItem(
                      value: _Action.pin,
                      child: ListTile(leading: Icon(Icons.password), title: Text('Réinitialiser le PIN')),
                    ),
                    m.actif
                        ? const PopupMenuItem(
                            value: _Action.desactiver,
                            child: ListTile(leading: Icon(Icons.block), title: Text('Désactiver le compte')),
                          )
                        : const PopupMenuItem(
                            value: _Action.reactiver,
                            child: ListTile(leading: Icon(Icons.check_circle_outline), title: Text('Réactiver le compte')),
                          ),
                  ],
                )
              : null,
        ),
      ),
    );
  }
}

/// Formulaire de création (membre null) ou de modification d'un employé.
Future<void> ouvrirFormulaireUtilisateur(
  BuildContext context, {
  required List<RoleEmploye> roles,
  MembrePersonnel? membre,
}) async {
  final nom = await showDialog<String>(
    context: context,
    builder: (_) => _FormulaireUtilisateur(roles: roles, membre: membre),
  );
  if (nom != null && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(membre == null ? '$nom a été créé.' : '$nom a été modifié.')));
  }
}

class _FormulaireUtilisateur extends ConsumerStatefulWidget {
  const _FormulaireUtilisateur({required this.roles, this.membre});

  final List<RoleEmploye> roles;
  final MembrePersonnel? membre;

  @override
  ConsumerState<_FormulaireUtilisateur> createState() => _FormulaireUtilisateurState();
}

class _FormulaireUtilisateurState extends ConsumerState<_FormulaireUtilisateur> {
  final _cle = GlobalKey<FormState>();
  late final _prenom = TextEditingController(text: widget.membre?.prenom ?? '');
  late final _nom = TextEditingController(text: widget.membre?.nomFamille ?? '');
  late final _telephone = TextEditingController(text: widget.membre?.telephone ?? '');
  final _pin = TextEditingController();
  late RoleEmploye? _role =
      widget.membre != null && widget.roles.contains(widget.membre!.role) ? widget.membre!.role : null;
  bool _envoi = false;
  String? _erreur;

  bool get _creation => widget.membre == null;

  @override
  void dispose() {
    _prenom.dispose();
    _nom.dispose();
    _telephone.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _enregistrer() async {
    if (!_cle.currentState!.validate()) return;
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      await ref.read(actionsManagerProvider).enregistrerUtilisateur(FicheUtilisateur(
            id: widget.membre?.id,
            prenom: _prenom.text.trim(),
            nom: _nom.text.trim(),
            role: _role!,
            telephone: normaliserTelephone(_telephone.text),
            pin: _creation ? _pin.text : null,
          ));
      if (mounted) Navigator.pop(context, '${_prenom.text.trim()} ${_nom.text.trim()}');
    } on Failure catch (f) {
      if (mounted) setState(() => _erreur = f.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String? requis(String? v, String message) => (v == null || v.trim().isEmpty) ? message : null;

    return AlertDialog(
      title: Text(_creation ? 'Nouvel employé' : 'Modifier ${widget.membre!.nom}'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _cle,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: const ValueKey('champ-prenom'),
                  controller: _prenom,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 60,
                  decoration: const InputDecoration(labelText: 'Prénom', counterText: ''),
                  validator: (v) => requis(v, 'Indiquez le prénom.'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  key: const ValueKey('champ-nom'),
                  controller: _nom,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 60,
                  decoration: const InputDecoration(labelText: 'Nom', counterText: ''),
                  validator: (v) => requis(v, 'Indiquez le nom.'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<RoleEmploye>(
                  key: const ValueKey('champ-role'),
                  initialValue: _role,
                  decoration: const InputDecoration(labelText: 'Rôle'),
                  items: [
                    for (final r in widget.roles) DropdownMenuItem(value: r, child: Text(r.libelle)),
                  ],
                  onChanged: (r) => setState(() => _role = r),
                  validator: (r) => r == null ? 'Choisissez le rôle.' : null,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  key: const ValueKey('champ-telephone-employe'),
                  controller: _telephone,
                  keyboardType: TextInputType.phone,
                  maxLength: AppConstants.longueurTelephone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Numéro de téléphone',
                    helperText: '${AppConstants.longueurTelephone} chiffres · sert d’identifiant de connexion',
                    counterText: '',
                  ),
                  validator: (v) => telephoneValide(v ?? '') ? null : const TelephoneInvalideFailure().message,
                ),
                if (_creation) ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    key: const ValueKey('champ-pin-initial'),
                    controller: _pin,
                    keyboardType: TextInputType.number,
                    maxLength: AppConstants.pinMax,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Code PIN initial',
                      helperText: '${AppConstants.pinMin} à ${AppConstants.pinMax} chiffres, à communiquer à l’employé',
                      counterText: '',
                    ),
                    validator: (v) => pinValide(v ?? '') ? null : const PinInvalideFailure().message,
                  ),
                ],
                if (_erreur != null) ...[
                  const SizedBox(height: 12),
                  Text(_erreur!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _envoi ? null : () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: _envoi ? null : _enregistrer,
          child: Text(_creation ? 'Créer le compte' : 'Enregistrer'),
        ),
      ],
    );
  }
}

class _DialogueNouveauPin extends ConsumerStatefulWidget {
  const _DialogueNouveauPin({required this.membre});

  final MembrePersonnel membre;

  @override
  ConsumerState<_DialogueNouveauPin> createState() => _DialogueNouveauPinState();
}

class _DialogueNouveauPinState extends ConsumerState<_DialogueNouveauPin> {
  final _pin = TextEditingController();
  bool _envoi = false;
  String? _erreur;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _valider() async {
    if (!pinValide(_pin.text)) {
      setState(() => _erreur = const PinInvalideFailure().message);
      return;
    }
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    final messager = ScaffoldMessenger.of(context);
    try {
      await ref.read(actionsManagerProvider).reinitialiserPin(widget.membre, _pin.text);
      if (!mounted) return;
      Navigator.pop(context);
      messager
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Nouveau code PIN enregistré pour ${widget.membre.nom}.')));
    } on Failure catch (f) {
      if (mounted) setState(() => _erreur = f.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Réinitialiser le code PIN'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.membre.nom} sera déconnecté et devra utiliser ce nouveau code. '
              'Un compte bloqué après trop d’essais est aussi débloqué.',
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('champ-nouveau-pin'),
              controller: _pin,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: AppConstants.pinMax,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Nouveau code PIN',
                helperText: '${AppConstants.pinMin} à ${AppConstants.pinMax} chiffres',
                errorText: _erreur,
                counterText: '',
              ),
              onSubmitted: (_) => _valider(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _envoi ? null : () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(onPressed: _envoi ? null : _valider, child: const Text('Enregistrer')),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_constants.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/install/installation.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/marque_bik.dart';
import '../../domain/usecases/connexion_par_telephone.dart';
import '../controllers/session_controller.dart';

/// Écran de connexion : numéro de téléphone + code PIN (4 à 6 chiffres),
/// validés par le serveur, qui renvoie le rôle et l'établissement de l'employé.
/// Aucune liste de profils n'est affichée.
class ConnexionPage extends ConsumerStatefulWidget {
  const ConnexionPage({super.key});

  @override
  ConsumerState<ConnexionPage> createState() => _ConnexionPageState();
}

class _ConnexionPageState extends ConsumerState<ConnexionPage> {
  final _telephone = TextEditingController();
  final _pin = TextEditingController();
  final _focusPin = FocusNode();
  bool _pinVisible = false;
  bool _verification = false;
  String? _erreur;
  DateTime? _bloqueJusqua;
  Timer? _minuteur;

  @override
  void initState() {
    super.initState();
    // Lire le message d'expiration après le premier rendu (ref disponible via ConsumerStatefulWidget).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final etat = ref.read(sessionControllerProvider).valueOrNull;
      if (etat is EmployeDeconnecte && etat.messageExpiration != null) {
        setState(() => _erreur = etat.messageExpiration);
      }
    });
  }

  bool get _bloque =>
      _bloqueJusqua != null && DateTime.now().isBefore(_bloqueJusqua!);

  bool get _saisieComplete =>
      telephoneValide(_telephone.text) && pinValide(_pin.text);

  @override
  void dispose() {
    _minuteur?.cancel();
    _telephone.dispose();
    _pin.dispose();
    _focusPin.dispose();
    super.dispose();
  }

  Future<void> _connecter() async {
    if (_verification || _bloque) return;
    if (!telephoneValide(_telephone.text)) {
      setState(() => _erreur = const TelephoneInvalideFailure().message);
      return;
    }
    if (!pinValide(_pin.text)) {
      setState(() => _erreur = const PinInvalideFailure().message);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _verification = true;
      _erreur = null;
    });
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .connecter(telephone: _telephone.text, pin: _pin.text);
      // Succès : le routeur ouvre l'interface du rôle.
    } on Failure catch (f) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      _pin.clear();
      setState(() => _erreur = f.message);
      if (f is CompteBloqueFailure) _demarrerBlocage(f.secondesRestantes);
    } finally {
      if (mounted) setState(() => _verification = false);
    }
  }

  void _demarrerBlocage(int secondes) {
    _bloqueJusqua = DateTime.now().add(Duration(seconds: secondes));
    _minuteur?.cancel();
    _minuteur = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (!_bloque) {
        t.cancel();
        setState(() {
          _bloqueJusqua = null;
          _erreur = null;
        });
      } else {
        setState(() {});
      }
    });
  }

  String _compteARebours() {
    final s = _bloqueJusqua!.difference(DateTime.now()).inSeconds + 1;
    return s >= 60
        ? '${s ~/ 60} min ${(s % 60).toString().padLeft(2, '0')} s'
        : '$s s';
  }

  Future<void> _installerPwa() async {
    try {
      final installee = await installerPwa();
      if (!mounted) return;
      if (installee) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Installation de BIK Resto confirmée.')),
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Installer BIK Resto'),
            content: const Text(
              'Dans le menu de votre navigateur, choisissez « Installer l’application » '
              'ou « Ajouter à l’écran d’accueil ». Sur iPhone/iPad, utilisez le menu Partager de Safari.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Compris'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossible de lancer l’installation : $e')),
      );
    }
  }

  void _telechargerApk() {
    try {
      telechargerApkAndroid();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Téléchargement de l’application Android lancé.')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossible de télécharger l’application : $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Écouter les transitions de session pour afficher le message d'expiration.
    ref.listen<AsyncValue<EtatSession>>(sessionControllerProvider, (_, next) {
      final etat = next.valueOrNull;
      if (etat is EmployeDeconnecte &&
          etat.messageExpiration != null &&
          mounted) {
        setState(() => _erreur = etat.messageExpiration);
      }
    });
    return AmbianceRole(
      ambiance: Ambiance.serveuse,
      child: Builder(builder: _contenu),
    );
  }

  Widget _contenu(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final message = _bloque
        ? 'Trop de tentatives. Réessayez dans ${_compteARebours()}.'
        : _erreur;

    InputDecoration champ(String libelle, IconData icone,
            {String? aide, Widget? suffixe}) =>
        InputDecoration(
          labelText: libelle,
          helperText: aide,
          prefixIcon: Icon(icone),
          suffixIcon: suffixe,
          filled: true,
          fillColor: couleurs.surfaceContainerLowest,
          counterText: '',
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: couleurs.outlineVariant),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: couleurs.outlineVariant),
          ),
        );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Logo BIK Resto + signature « Business Intelligence By Klevis »
                    const Center(child: MarqueBik()),
                    const SizedBox(height: 18),
                    Text(
                      'Connectez-vous avec votre numéro de téléphone et votre code PIN',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14, color: couleurs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 28),
                    TextField(
                      key: const ValueKey('champ-telephone'),
                      controller: _telephone,
                      enabled: !_verification,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      maxLength: AppConstants.longueurTelephone,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: champ(
                        'Numéro de téléphone',
                        Icons.phone_outlined,
                        aide: '${AppConstants.longueurTelephone} chiffres',
                      ),
                      onChanged: (_) => setState(() => _erreur = null),
                      onSubmitted: (_) => _focusPin.requestFocus(),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const ValueKey('champ-pin'),
                      controller: _pin,
                      focusNode: _focusPin,
                      enabled: !_verification,
                      obscureText: !_pinVisible,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      maxLength: AppConstants.pinMax,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: champ(
                        'Code PIN',
                        Icons.lock_outline,
                        aide:
                            '${AppConstants.pinMin} à ${AppConstants.pinMax} chiffres',
                        suffixe: IconButton(
                          tooltip: _pinVisible
                              ? 'Masquer le code'
                              : 'Afficher le code',
                          icon: Icon(_pinVisible
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined),
                          onPressed: () =>
                              setState(() => _pinVisible = !_pinVisible),
                        ),
                      ),
                      onChanged: (_) => setState(() => _erreur = null),
                      onSubmitted: (_) => _connecter(),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      child: message == null
                          ? const SizedBox(height: 16)
                          : Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Row(
                                children: [
                                  Icon(Icons.error_outline,
                                      color: couleurs.error, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      message,
                                      key: const ValueKey('message-connexion'),
                                      style: TextStyle(
                                          color: couleurs.error,
                                          fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                        backgroundColor: Neutres.ambreFonce,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                        textStyle: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      onPressed: _verification || _bloque || !_saisieComplete
                          ? null
                          : _connecter,
                      child: _verification
                          ? const SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2.5, color: Colors.white),
                            )
                          : const Text('Se connecter'),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Code oublié ou compte bloqué ? Demandez au manager de réinitialiser votre code PIN.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12, color: couleurs.onSurfaceVariant),
                    ),
                    if (kIsWeb) ...[
                      const SizedBox(height: 20),
                      OutlinedButton.icon(
                        key: const ValueKey('installer-pwa'),
                        onPressed: _installerPwa,
                        icon: const Icon(Icons.install_mobile),
                        label: const Text('Installer l’application'),
                      ),
                      TextButton.icon(
                        key: const ValueKey('telecharger-apk-android'),
                        onPressed: _telechargerApk,
                        icon: const Icon(Icons.android),
                        label: const Text('Télécharger l’APK Android'),
                      ),
                    ],
                    const SizedBox(height: 28),
                    // Pied de page : nom complet et version
                    Text(
                      '${AppConstants.nomComplet} · v${AppConstants.version}',
                      key: const ValueKey('pied-de-page-bik'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 0.3,
                          color: couleurs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

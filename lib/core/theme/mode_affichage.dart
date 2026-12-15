import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../di/providers.dart';
import 'app_theme.dart';

const _cle = 'mode_affichage';

/// Mode d'affichage choisi par l'utilisateur, mémorisé sur l'appareil.
final modeAffichageProvider = StateNotifierProvider<ModeAffichageNotifier, ModeAffichage>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.read(sharedPreferencesProvider);
  } catch (_) {
    prefs = null; // tests sans préférences : pas de persistance
  }
  return ModeAffichageNotifier(prefs);
});

class ModeAffichageNotifier extends StateNotifier<ModeAffichage> {
  ModeAffichageNotifier(this._prefs)
      : super(ModeAffichage.values.firstWhere(
          (m) => m.name == _prefs?.getString(_cle),
          orElse: () => ModeAffichage.auto,
        ));

  final SharedPreferences? _prefs;

  void choisir(ModeAffichage mode) {
    state = mode;
    _prefs?.setString(_cle, mode.name);
  }
}

extension ModeAffichageLibelle on ModeAffichage {
  String get libelle => switch (this) {
        ModeAffichage.auto => 'Automatique (selon le poste)',
        ModeAffichage.clair => 'Mode clair',
        ModeAffichage.sombre => 'Mode sombre',
      };

  IconData get icone => switch (this) {
        ModeAffichage.auto => Icons.brightness_auto_outlined,
        ModeAffichage.clair => Icons.light_mode_outlined,
        ModeAffichage.sombre => Icons.dark_mode_outlined,
      };
}

/// Bouton de la barre d'actions : choix Automatique / Clair / Sombre.
class BoutonModeAffichage extends ConsumerWidget {
  const BoutonModeAffichage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(modeAffichageProvider);
    return PopupMenuButton<ModeAffichage>(
      tooltip: 'Apparence : ${mode.libelle}',
      icon: Icon(mode.icone),
      initialValue: mode,
      onSelected: ref.read(modeAffichageProvider.notifier).choisir,
      itemBuilder: (_) => [
        for (final m in ModeAffichage.values)
          PopupMenuItem(
            value: m,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(m.icone),
              title: Text(m.libelle),
              trailing: m == mode ? const Icon(Icons.check, size: 18) : null,
            ),
          ),
      ],
    );
  }
}

/// Sélecteur en ligne (Auto / Clair / Sombre), pour les menus « Plus ».
class SelecteurModeAffichage extends ConsumerWidget {
  const SelecteurModeAffichage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(modeAffichageProvider);
    return SegmentedButton<ModeAffichage>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: ModeAffichage.auto, icon: Icon(Icons.brightness_auto_outlined), label: Text('Auto')),
        ButtonSegment(value: ModeAffichage.clair, icon: Icon(Icons.light_mode_outlined), label: Text('Clair')),
        ButtonSegment(value: ModeAffichage.sombre, icon: Icon(Icons.dark_mode_outlined), label: Text('Sombre')),
      ],
      selected: {mode},
      onSelectionChanged: (s) {
        Navigator.of(context).maybePop();
        ref.read(modeAffichageProvider.notifier).choisir(s.first);
      },
    );
  }
}

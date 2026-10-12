import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fcfa.dart';
import '../../domain/entities/manager_entities.dart';
import '../controllers/manager_providers.dart';

final _fmtDate  = DateFormat('dd/MM HH:mm');
final _fmtHeure = DateFormat('HH:mm');

class VueRemisesCaisse extends ConsumerStatefulWidget {
  const VueRemisesCaisse({super.key});

  @override
  ConsumerState<VueRemisesCaisse> createState() => _VueRemisesCaisseState();
}

class _VueRemisesCaisseState extends ConsumerState<VueRemisesCaisse> {
  String? _filtre; // null = toutes

  List<RemiseCaisseManager> _filtrer(List<RemiseCaisseManager> liste) =>
      _filtre == null ? liste : liste.where((r) => r.statut == _filtre).toList();

  Future<void> _valider(RemiseCaisseManager remise) async {
    try {
      await ref.read(managerRepositoryProvider).validerRemiseCaisse(remise.commandeId);
      ref.invalidate(remisesCaisseProvider);
      ref.invalidate(commandesManagerProvider);
    } on Failure catch (f) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(f.message)));
    }
  }

  Future<void> _refuser(RemiseCaisseManager remise) async {
    try {
      await ref.read(managerRepositoryProvider).refuserRemiseCaisse(remise.commandeId);
      ref.invalidate(remisesCaisseProvider);
      ref.invalidate(commandesManagerProvider);
    } on Failure catch (f) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(f.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(remisesCaisseProvider);

    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$e', style: const TextStyle(color: Neon.gris)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => ref.invalidate(remisesCaisseProvider),
              child: const Text('Réessayer'),
            ),
          ],
        ),
      ),
      data: (toutes) {
        final liste = _filtrer(toutes);
        final nbEnAttente =
            toutes.where((r) => r.statut == 'en_attente').length;

        return Column(
          children: [
            // ─── Filtres ─────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _Chip(
                      label: 'Toutes',
                      actif: _filtre == null,
                      badge: toutes.length,
                      onTap: () => setState(() => _filtre = null),
                    ),
                    const SizedBox(width: 8),
                    _Chip(
                      label: 'En attente',
                      actif: _filtre == 'en_attente',
                      badge: nbEnAttente,
                      couleur: Neon.ambre,
                      onTap: () => setState(() => _filtre = 'en_attente'),
                    ),
                    const SizedBox(width: 8),
                    _Chip(
                      label: 'Acceptées',
                      actif: _filtre == 'accepte',
                      badge: toutes.where((r) => r.statut == 'accepte').length,
                      couleur: Neon.emeraude,
                      onTap: () => setState(() => _filtre = 'accepte'),
                    ),
                    const SizedBox(width: 8),
                    _Chip(
                      label: 'Refusées',
                      actif: _filtre == 'refuse',
                      badge: toutes.where((r) => r.statut == 'refuse').length,
                      couleur: Neon.crimson,
                      onTap: () => setState(() => _filtre = 'refuse'),
                    ),
                  ],
                ),
              ),
            ),
            // ─── Liste ───────────────────────────────────────────────────
            Expanded(
              child: liste.isEmpty
                  ? Center(
                      child: Text(
                        'Aucune remise${_filtre != null ? ' dans ce filtre' : ''}',
                        style: const TextStyle(color: Neon.gris),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () async => ref.invalidate(remisesCaisseProvider),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: liste.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => _CarteRemise(
                          remise: liste[i],
                          onValider: liste[i].enAttente ? () => _valider(liste[i]) : null,
                          onRefuser: liste[i].enAttente ? () => _refuser(liste[i]) : null,
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Carte d'une remise
// ─────────────────────────────────────────────────────────────────────────────

class _CarteRemise extends StatefulWidget {
  const _CarteRemise({
    required this.remise,
    this.onValider,
    this.onRefuser,
  });

  final RemiseCaisseManager remise;
  final Future<void> Function()? onValider;
  final Future<void> Function()? onRefuser;

  @override
  State<_CarteRemise> createState() => _CarteRemiseState();
}

class _CarteRemiseState extends State<_CarteRemise> {
  bool _chargement = false;

  Future<void> _appeler(Future<void> Function()? cb) async {
    if (cb == null) return;
    setState(() => _chargement = true);
    try {
      await cb();
    } finally {
      if (mounted) setState(() => _chargement = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.remise;
    final (couleurStatut, labelStatut) = switch (r.statut) {
      'en_attente' => (Neon.ambre,   'En attente'),
      'accepte'    => (Neon.emeraude, 'Acceptée'),
      _            => (Neon.crimson,  'Refusée'),
    };

    return Container(
      decoration: BoxDecoration(
        color: Neon.carte,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: r.enAttente
              ? Neon.ambre.withValues(alpha: 0.4)
              : couleurStatut.withValues(alpha: 0.15),
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ─── En-tête ─────────────────────────────────────────
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.serveuseNom,
                      style: const TextStyle(
                          color: Neon.texte,
                          fontWeight: FontWeight.w700,
                          fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Commande #${r.numero ?? '—'} · ${_fmtDate.format(r.createdAt)}',
                      style: const TextStyle(color: Neon.gris, fontSize: 12),
                    ),
                  ],
                ),
              ),
              // Badge statut
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: couleurStatut.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: couleurStatut.withValues(alpha: 0.4)),
                ),
                child: Text(
                  labelStatut,
                  style: TextStyle(
                    color: couleurStatut,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // ─── Détails ─────────────────────────────────────────
          Row(
            children: [
              _Info('Montant', Fcfa.formater(r.montant), gras: true),
              const SizedBox(width: 20),
              if (r.modePaiement != null)
                _Info('Mode', _libellePaiement(r.modePaiement!)),
              if (r.validatedAt != null) ...[
                const SizedBox(width: 20),
                _Info('Traité à', _fmtHeure.format(r.validatedAt!)),
              ],
            ],
          ),
          // ─── Actions (en_attente uniquement) ─────────────────
          if (r.enAttente) ...[
            const SizedBox(height: 12),
            if (_chargement)
              const SizedBox(
                height: 36,
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF047857),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        textStyle: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      onPressed: () => _appeler(widget.onValider),
                      icon: const Icon(Icons.check_circle_outline, size: 16),
                      label: const Text('Valider'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Neon.crimson,
                        side: BorderSide(color: Neon.crimson.withValues(alpha: 0.6)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        textStyle: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      onPressed: () => _appeler(widget.onRefuser),
                      icon: const Icon(Icons.cancel_outlined, size: 16),
                      label: const Text('Refuser'),
                    ),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.actif,
    required this.badge,
    required this.onTap,
    this.couleur,
  });

  final String label;
  final bool actif;
  final int badge;
  final VoidCallback onTap;
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    final c = couleur ?? Neon.emeraude;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: actif ? c.withValues(alpha: 0.15) : Neon.carte,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: actif ? c : Neon.gris.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: actif ? c : Neon.gris,
                fontWeight: actif ? FontWeight.w600 : FontWeight.normal,
                fontSize: 13,
              ),
            ),
            if (badge > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$badge',
                  style: TextStyle(
                    color: c,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.label, this.valeur, {this.gras = false});

  final String label;
  final String valeur;
  final bool gras;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(color: Neon.gris, fontSize: 11)),
          Text(
            valeur,
            style: TextStyle(
              color: Neon.texte,
              fontWeight: gras ? FontWeight.w700 : FontWeight.w500,
              fontSize: gras ? 15 : 13,
            ),
          ),
        ],
      );
}

String _libellePaiement(String code) => switch (code) {
      'espece'       => 'Espèces',
      'mobile_money' => 'Mobile Money',
      'carte'        => 'Carte',
      _              => code,
    };

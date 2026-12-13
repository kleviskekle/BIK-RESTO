import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';

import '../../../../core/di/providers.dart';
import '../../../auth/domain/entities/restaurant.dart';
import '../../../auth/presentation/controllers/session_controller.dart';
import '../../../serveuse/domain/entities/produit.dart';
import '../../domain/entities/achats_entities.dart';
import '../../domain/entities/alertes_entities.dart';
import '../../domain/entities/analyses.dart';
import '../../domain/entities/arrete_caisse.dart';
import '../../domain/entities/benefices_entities.dart';
import '../../domain/entities/catalogue_entities.dart';
import '../../domain/entities/charges_fixes_entities.dart';
import '../../domain/entities/manager_entities.dart';
import '../../domain/entities/rapport_entities.dart';
import '../../domain/entities/suggestion_manager_entities.dart';
import '../../domain/entities/ventes_entities.dart';

/// Établissement actif dans le switcher multi-restaurant (null = le propre établissement).
final restaurantActifManagerProvider = StateProvider.autoDispose<String?>((ref) => null);

final restaurantsAccessiblesProvider = FutureProvider.autoDispose<List<Restaurant>>(
  (ref) => ref.watch(managerRepositoryProvider).restaurantsAccessibles(),
);

final tableauBordProvider = FutureProvider.autoDispose<TableauBord>((ref) {
  final rid = ref.watch(restaurantActifManagerProvider);
  return ref.watch(managerRepositoryProvider).tableauBord(restaurantId: rid);
});

final commandesManagerProvider = FutureProvider.autoDispose<List<CommandeManager>>(
  (ref) => ref.watch(managerRepositoryProvider).commandes(),
);

/// Critère de tri du Top produits : 'conversion' | 'commission' | 'ventes'.
final critereTopProduitsProvider = StateProvider<String>((ref) => 'conversion');

/// Classement des produits à fort taux (30 jours).
final topProduitsSuggestionsProvider = FutureProvider.autoDispose<List<TopProduitSuggestion>>(
  (ref) {
    final critere = ref.watch(critereTopProduitsProvider);
    return ref.watch(managerRepositoryProvider).topProduitsSuggestions(critere: critere);
  },
);

final remisesCaisseProvider = FutureProvider.autoDispose<List<RemiseCaisseManager>>(
  (ref) => ref.watch(managerRepositoryProvider).listeRemisesCaisse(),
);

final sessionsCaisseProvider = FutureProvider.autoDispose<List<SessionCaisse>>(
  (ref) => ref.watch(managerRepositoryProvider).sessionsCaisse(),
);

/// Carte des produits (pour ajouter un article à une commande).
final produitsManagerProvider = FutureProvider.autoDispose<List<Produit>>(
  (ref) => ref.watch(commandeRepositoryProvider).listerProduits(),
);

final catalogueProvider = FutureProvider.autoDispose<List<ActiviteCatalogue>>(
  (ref) => ref.watch(managerRepositoryProvider).catalogue(),
);

final personnelProvider = FutureProvider.autoDispose<List<MembrePersonnel>>(
  (ref) => ref.watch(managerRepositoryProvider).personnel(),
);

/// Bilan du jour du poste grillade (catégorie Brochettes).
final bilanBrochettesProvider = FutureProvider.autoDispose<BilanPoste>(
  (ref) => ref.watch(managerRepositoryProvider).bilanPoste('grill'),
);

final syntheseServeusesProvider = FutureProvider.autoDispose<List<SyntheseServeuse>>(
  (ref) => ref.watch(managerRepositoryProvider).syntheseServeuses(),
);

final reactiviteProvider = FutureProvider.autoDispose<ReactiviteService>(
  (ref) => ref.watch(managerRepositoryProvider).reactivite(),
);

/// Arrêté de caisse en cours (encaissements par agent depuis le dernier arrêté).
final arreteEnCoursProvider = FutureProvider.autoDispose<ArreteEnCours>(
  (ref) => ref.watch(managerRepositoryProvider).arreteEnCours(),
);

final historiqueArretesProvider = FutureProvider.autoDispose<List<ArreteCaisse>>(
  (ref) => ref.watch(managerRepositoryProvider).historiqueArretes(),
);

/// Période du module Analyses (aujourd'hui par défaut).
final periodeAnalyseProvider = StateProvider.autoDispose<PeriodeAnalyse>(
  (ref) => PeriodeAnalyse.pour(TypePeriode.aujourdhui, DateTime.now()),
);

final analysesProvider = FutureProvider.autoDispose<Analyses>((ref) {
  final p = ref.watch(periodeAnalyseProvider);
  return ref.watch(managerRepositoryProvider).analyses(p.debut, p.fin);
});

final statsChargesFixesProvider = FutureProvider.autoDispose<StatsChargesFixes>(
  (ref) => ref.watch(managerRepositoryProvider).statsChargesFixes(),
);

final cataloguesAchatsProvider = FutureProvider.autoDispose<List<CatalogueAchat>>(
  (ref) => ref.watch(managerRepositoryProvider).cataloguesAchats(),
);

final categoriesAchatsProvider = FutureProvider.autoDispose<List<CategorieAchat>>(
  (ref) => ref.watch(managerRepositoryProvider).categoriesAchats(),
);

final achatsAnneeProvider = FutureProvider.autoDispose<List<Achat>>(
  (ref) => ref.watch(managerRepositoryProvider).listerAchatsAnnee(),
);

final suppressionsAchatsProvider =
    FutureProvider.autoDispose<List<SuppressionAchat>>(
  (ref) => ref.watch(managerRepositoryProvider).listeSuppressionsAchats(),
);

final filtreCommandesProvider =
    StateProvider.autoDispose<FiltreCommandes>((ref) => FiltreCommandes.aEncaisser);

final tempsReelManagerProvider = StateProvider.autoDispose<bool>((ref) => false);

void _toutActualiser(Ref ref) {
  ref.invalidate(tableauBordProvider);
  ref.invalidate(bilanBrochettesProvider);
  ref.invalidate(reactiviteProvider);
  ref.invalidate(syntheseServeusesProvider);
  ref.invalidate(commandesManagerProvider);
  ref.invalidate(sessionsCaisseProvider);
  ref.invalidate(personnelProvider);
  ref.invalidate(arreteEnCoursProvider);
}

void _catalogueModifie(Ref ref) {
  ref.invalidate(catalogueProvider);
  ref.invalidate(produitsManagerProvider);
  ref.invalidate(bilanBrochettesProvider);
}

/// À surveiller par la page : abonnement temps réel + actualisation de
/// secours toutes les 30 s. Chaque modification de commande rafraîchit les
/// trois vues (regroupées sur 400 ms).
final synchroManagerProvider = Provider.autoDispose<void>((ref) {
  Timer? differe;
  void bientot() {
    differe?.cancel();
    differe = Timer(const Duration(milliseconds: 400), () => _toutActualiser(ref));
  }

  // watch : l'abonnement se crée dès que la session est chargée.
  final restaurantId = ref.watch(sessionControllerProvider.select((s) {
    final etat = s.valueOrNull;
    return etat is EmployeConnecte ? etat.restaurant.id : null;
  }));
  if (restaurantId != null) {
    final abonnement = ref.read(managerRepositoryProvider).suivreChangements(restaurantId).listen((e) {
      switch (e) {
        case EvenementTempsReel.connecte:
          ref.read(tempsReelManagerProvider.notifier).state = true;
          bientot();
        case EvenementTempsReel.deconnecte:
          ref.read(tempsReelManagerProvider.notifier).state = false;
        case EvenementTempsReel.changement:
          bientot();
      }
    });
    ref.onDispose(abonnement.cancel);
  }

  final secours = Timer.periodic(const Duration(seconds: 30), (_) => _toutActualiser(ref));
  ref.onDispose(() {
    secours.cancel();
    differe?.cancel();
  });
});

/// Actions du manager. Chaque action rafraîchit les vues ; les erreurs
/// remontent en `Failure` pour être affichées.
/// (Pas d'autoDispose : une action en cours doit pouvoir se terminer même si
/// le dialogue qui l'a lancée est fermé.)
final actionsManagerProvider = Provider<ActionsManager>((ref) => ActionsManager(ref));

class ActionsManager {
  ActionsManager(this._ref);

  final Ref _ref;

  Future<T> _puisActualiser<T>(Future<T> Function() action) async {
    try {
      return await action();
    } finally {
      _toutActualiser(_ref);
    }
  }

  Future<void> encaisser(CommandeManager c, ModePaiement mode) =>
      _puisActualiser(() async {
        await _ref.read(managerRepositoryProvider).encaisser(c.id, mode);
        // Crédite les commissions de suggestion pour cette commande (idempotent).
        await _ref.read(suggestionRepositoryProvider).crediterCommissions(c.id);
      });

  Future<void> annuler(CommandeManager c, String motif) =>
      _puisActualiser(() => _ref.read(managerRepositoryProvider).annuler(c.id, motif.trim()));

  Future<void> modifier(CommandeManager c, Map<String, int> quantites) =>
      _puisActualiser(() => _ref.read(managerRepositoryProvider).modifier(c.id, quantites));

  Future<ResultatCloture> cloturer(SessionCaisse s, int montantReel) =>
      _puisActualiser(() => _ref.read(managerRepositoryProvider).cloturer(s.id, montantReel));

  Future<String> enregistrerActivite(FicheActivite f) async {
    try {
      return await _ref.read(managerRepositoryProvider).enregistrerActivite(f);
    } finally {
      _catalogueModifie(_ref);
    }
  }

  Future<void> supprimerActivite(ActiviteCatalogue a) async {
    try {
      await _ref.read(managerRepositoryProvider).supprimerActivite(a.id);
    } finally {
      _catalogueModifie(_ref);
    }
  }

  Future<void> enregistrerArticle(ArticleCatalogue a) async {
    try {
      await _ref.read(managerRepositoryProvider).enregistrerArticle(a);
    } finally {
      _catalogueModifie(_ref);
    }
  }

  /// Envoie une image d'article dans le stockage Supabase ; renvoie son URL.
  Future<String> televerserImage(Uint8List octets, String extension) =>
      _ref.read(managerRepositoryProvider).televerserImage(octets, extension);

  /// Valide l'arrêté de caisse ; renvoie le rapport financier.
  Future<ArreteCaisse> cloturerArrete(Map<String, int> comptages) async {
    try {
      return await _ref.read(managerRepositoryProvider).cloturerArrete(comptages);
    } finally {
      _toutActualiser(_ref);
      _ref.invalidate(historiqueArretesProvider);
    }
  }

  Future<void> _puisActualiserPersonnel(Future<void> Function() action) async {
    try {
      await action();
    } finally {
      _ref.invalidate(personnelProvider);
    }
  }

  Future<void> enregistrerUtilisateur(FicheUtilisateur fiche) =>
      _puisActualiserPersonnel(() => _ref.read(managerRepositoryProvider).enregistrerUtilisateur(fiche));

  Future<void> reinitialiserPin(MembrePersonnel m, String pin) =>
      _puisActualiserPersonnel(() => _ref.read(managerRepositoryProvider).reinitialiserPin(m.id, pin));

  Future<void> definirActif(MembrePersonnel m, bool actif) =>
      _puisActualiserPersonnel(() => _ref.read(managerRepositoryProvider).definirActif(m.id, actif));

  /// Renvoie true si l'article a été archivé (déjà vendu) plutôt que supprimé.
  Future<bool> supprimerArticle(ArticleCatalogue a) async {
    try {
      return await _ref.read(managerRepositoryProvider).supprimerArticle(a.id!);
    } finally {
      _catalogueModifie(_ref);
    }
  }

  // --- Module Achats ---

  Future<void> enregistrerAchat({
    required String categorieId,
    required int montant,
    String? note,
    required DateTime acheteLe,
  }) async {
    try {
      await _ref.read(managerRepositoryProvider).enregistrerAchat(
            categorieId: categorieId,
            montant: montant,
            note: note,
            acheteLe: acheteLe,
          );
    } finally {
      _ref.invalidate(achatsAnneeProvider);
      _ref.invalidate(tableauBordProvider);
    }
  }

  Future<void> supprimerAchat(String id) async {
    try {
      await _ref.read(managerRepositoryProvider).supprimerAchat(id);
    } finally {
      _ref.invalidate(achatsAnneeProvider);
      _ref.invalidate(suppressionsAchatsProvider);
    }
  }

  Future<CategorieAchat> enregistrerCategorieAchat({
    required String nom,
    required String emoji,
  }) async {
    final cat = await _ref
        .read(managerRepositoryProvider)
        .enregistrerCategorieAchat(nom: nom, emoji: emoji);
    _ref.invalidate(categoriesAchatsProvider);
    return cat;
  }

  Future<void> modifierCategorieAchat({
    required String id,
    required String nom,
    required String emoji,
  }) async {
    await _ref
        .read(managerRepositoryProvider)
        .modifierCategorieAchat(id: id, nom: nom, emoji: emoji);
    _ref.invalidate(categoriesAchatsProvider);
    _ref.invalidate(achatsAnneeProvider);
  }

  Future<void> lierCategorieAuCatalogue({
    required String categorieId,
    String? catalogueId,
  }) async {
    await _ref
        .read(managerRepositoryProvider)
        .lierCategorieAuCatalogue(categorieId: categorieId, catalogueId: catalogueId);
    _ref.invalidate(categoriesAchatsProvider);
    _ref.invalidate(achatsAnneeProvider);
    _ref.invalidate(cataloguesAchatsProvider);
  }

  Future<void> enregistrerCatalogueAchat({
    required String nom,
    required String emoji,
  }) async {
    await _ref
        .read(managerRepositoryProvider)
        .enregistrerCatalogueAchat(nom: nom, emoji: emoji);
    _ref.invalidate(cataloguesAchatsProvider);
  }

  // --- Module Charges Fixes ---

  Future<void> enregistrerChargeFixe({
    String? id,
    required String libelle,
    required int montantMensuel,
    required int ordrePriorite,
  }) async {
    try {
      await _ref.read(managerRepositoryProvider).enregistrerChargeFixe(
            id: id,
            libelle: libelle,
            montantMensuel: montantMensuel,
            ordrePriorite: ordrePriorite,
          );
    } finally {
      _ref.invalidate(statsChargesFixesProvider);
    }
  }

  Future<void> supprimerChargeFixe(String id) async {
    try {
      await _ref.read(managerRepositoryProvider).supprimerChargeFixe(id);
    } finally {
      _ref.invalidate(statsChargesFixesProvider);
    }
  }

  // --- Alertes automatiques ---

  Future<void> enregistrerSeuils(SeuilsAlertes seuils) async {
    try {
      await _ref.read(managerRepositoryProvider).enregistrerSeuils(seuils);
    } finally {
      _ref.invalidate(seuilsAlertesProvider);
    }
  }

  // --- Module Suggestions ---

  Future<String> enregistrerSuggestionRegle(FicheSuggestionRegle fiche) async {
    try {
      return await _ref.read(managerRepositoryProvider).enregistrerSuggestionRegle(fiche);
    } finally {
      _ref.invalidate(suggestionReglesProvider);
    }
  }

  Future<void> supprimerSuggestionRegle(String id) async {
    try {
      await _ref.read(managerRepositoryProvider).supprimerSuggestionRegle(id);
    } finally {
      _ref.invalidate(suggestionReglesProvider);
    }
  }
}

// --- Paliers de CA journalier ---

class _EtatPaliers {
  const _EtatPaliers({required this.dateJour, required this.dejaMontres});
  final String dateJour;
  final Set<int> dejaMontres;
}

class PaliersNotifier extends StateNotifier<_EtatPaliers> {
  PaliersNotifier() : super(_EtatPaliers(dateJour: _aujourdhui(), dejaMontres: {}));

  static String _aujourdhui() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  static List<int> _paliers(int ca) {
    const fixes = [25000, 50000, 75000, 100000, 150000, 200000];
    final result = List<int>.from(fixes);
    var p = 250000;
    while (p <= ca) {
      result.add(p);
      p += 50000;
    }
    return result;
  }

  /// Vérifie les paliers nouvellement franchis pour [ca]. Remet à zéro si le
  /// jour a changé. Renvoie la liste des paliers à notifier (vide = rien).
  List<int> verifier(int ca) {
    final auj = _aujourdhui();
    var etat = state;
    if (etat.dateJour != auj) {
      etat = _EtatPaliers(dateJour: auj, dejaMontres: {});
    }
    final nouveaux = _paliers(ca)
        .where((p) => p <= ca && !etat.dejaMontres.contains(p))
        .toList();
    if (nouveaux.isNotEmpty) {
      state = _EtatPaliers(dateJour: auj, dejaMontres: {...etat.dejaMontres, ...nouveaux});
    }
    return nouveaux;
  }
}

/// Paliers de CA journalier déjà notifiés. Non-autoDispose : l'état doit
/// survivre aux navigations pour ne pas ré-afficher les mêmes pop-ups.
final paliersNotifiesProvider =
    StateNotifierProvider<PaliersNotifier, _EtatPaliers>((ref) => PaliersNotifier());

// --- Module Bénéfices & Marges ---

/// Filtre temporel actif sur la page Bénéfices.
final periodeBeneficesProvider =
    StateProvider.autoDispose<PeriodeBenefices>((ref) => PeriodeBenefices.mois);

/// Catégorie sélectionnée (null = toutes).
final categorieBeneficesProvider = StateProvider.autoDispose<String?>((ref) => null);

/// Résultats pour la période et la catégorie sélectionnées.
final analyseBeneficesProvider =
    FutureProvider.autoDispose<AnalyseBenefices>((ref) {
  final periode = ref.watch(periodeBeneficesProvider);
  final (debut, fin) = periode.plage(DateTime.now());
  return ref.watch(managerRepositoryProvider).analyseBenefices(debut, fin);
});

/// KPIs financiers statiques : bénéfices + achats pour jour / mois / année.
final totauxFinanciersProvider = FutureProvider.autoDispose<TotauxFinanciers>((ref) {
  final rid = ref.watch(restaurantActifManagerProvider);
  return ref.watch(managerRepositoryProvider).statsFinancieresPeriodes(restaurantId: rid);
});

/// Bénéfices par catégorie pour la période sélectionnée dans la page Analyses.
/// Suit automatiquement periodeAnalyseProvider.
final analyseBeneficesAnalysesProvider =
    FutureProvider.autoDispose<AnalyseBenefices>((ref) {
  final p = ref.watch(periodeAnalyseProvider);
  return ref.watch(managerRepositoryProvider).analyseBenefices(p.debut, p.fin);
});

// --- Module Rapport (période) ---

enum TypeRapport { semaine, mois }

/// Bascule Semaine / Mois.
final typeRapportProvider = StateProvider.autoDispose<TypeRapport>(
  (ref) => TypeRapport.mois,
);

/// Lundi de la semaine sélectionnée pour le rapport hebdomadaire.
final semaineRapportProvider = StateProvider.autoDispose<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - (now.weekday - 1));
});

/// Rapport chargé selon le type et la période sélectionnée.
final rapportPeriodeProvider = FutureProvider.autoDispose<RapportPeriode>((ref) async {
  final type = ref.watch(typeRapportProvider);
  final rid  = ref.watch(restaurantActifManagerProvider);
  if (type == TypeRapport.mois) {
    final (annee, mois) = ref.watch(rapportMensuelParamsProvider);
    final r = await ref.watch(managerRepositoryProvider)
        .rapportMensuel(annee, mois, restaurantId: rid);
    return r.toRapportPeriode();
  } else {
    final lundi = ref.watch(semaineRapportProvider);
    final fin   = lundi.add(const Duration(days: 7));
    return ref.watch(managerRepositoryProvider)
        .rapportPeriode(lundi, fin, restaurantId: rid);
  }
});

// --- Module Rapport mensuel & Tendances ---

/// Paramètres du rapport mensuel : (annee, mois).
final rapportMensuelParamsProvider = StateProvider.autoDispose<(int, int)>(
  (ref) {
    final now = DateTime.now();
    return (now.year, now.month);
  },
);

/// Rapport mensuel chargé selon [rapportMensuelParamsProvider].
final rapportMensuelProvider = FutureProvider.autoDispose<RapportMensuel>((ref) {
  final (annee, mois) = ref.watch(rapportMensuelParamsProvider);
  final rid = ref.watch(restaurantActifManagerProvider);
  return ref.watch(managerRepositoryProvider).rapportMensuel(annee, mois, restaurantId: rid);
});

/// Courbes de tendance : CA / achats / bénéfice sur les 30 derniers jours.
final tendances30jProvider = FutureProvider.autoDispose<List<PointTendance>>((ref) {
  final rid = ref.watch(restaurantActifManagerProvider);
  return ref.watch(managerRepositoryProvider).tendances30j(restaurantId: rid);
});

// --- Alertes automatiques ---

final seuilsAlertesProvider = FutureProvider.autoDispose<SeuilsAlertes>(
  (ref) => ref.watch(managerRepositoryProvider).mesSeuils(),
);

// --- Module Ventes ---

final granulariteVentesProvider =
    StateProvider.autoDispose<GranulariteVentes>((ref) => GranulariteVentes.jour);

final anneeVentesProvider =
    StateProvider.autoDispose<int>((ref) => DateTime.now().year);

final ventesHistoriqueProvider = FutureProvider.autoDispose<List<PeriodeVentes>>((ref) {
  final g = ref.watch(granulariteVentesProvider);
  final a = ref.watch(anneeVentesProvider);
  return ref.watch(managerRepositoryProvider).ventesHistorique(g.code, annee: a);
});

// --- Module Suggestions ---

final suggestionReglesProvider = FutureProvider.autoDispose<List<SuggestionRegle>>(
  (ref) => ref.watch(managerRepositoryProvider).listerSuggestionRegles(),
);

final statsSuggestionsProvider = FutureProvider.autoDispose<StatsSuggestions>(
  (ref) => ref.watch(managerRepositoryProvider).statsSuggestions(),
);

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/domain/entities/role_employe.dart';
import '../../features/auth/presentation/controllers/session_controller.dart';
import '../../features/appels/presentation/appels_providers.dart';
import '../../features/serveuse/domain/entities/commande.dart';
import '../../features/mise_en_place/domain/mise_en_place.dart';
import '../../features/mise_en_place/presentation/mise_en_place_providers.dart';
import '../../features/stock_cuisine/domain/stock_cuisine.dart';
import '../../features/stock_cuisine/presentation/stock_cuisine_providers.dart';
import '../../shared/domain/evenement_temps_reel.dart';
import '../di/providers.dart';
import '../realtime/temps_reel_commandes.dart';
import 'alerte_systeme.dart';
import 'alertes_sonores.dart';

/// Commande qui attend une action sur un écran bloquant.
class AttenteBloquante {
  const AttenteBloquante({required this.id, required this.son, required this.titre, required this.texte});

  final String id;
  final SonAlerte son;
  final String titre;
  final String texte;
}

/// Veille des commandes quand l'application n'est pas au premier plan
/// (arrière-plan, autre application, écran éteint ou verrouillé).
///
/// En arrière-plan Flutter ne dessine plus : les écrans ne se reconstruisent
/// pas. La veille interroge donc directement le serveur (événement temps réel
/// ou toutes les [intervalle]) et, pour toute commande à traiter apparue
/// depuis la mise en arrière-plan, demande au système de ramener
/// l'application au premier plan ([AlerteSysteme.alerter]). L'écran bloquant
/// (son en boucle, compteur) prend ensuite le relais.
class VeilleCommandes {
  VeilleCommandes({
    required this.aTraiter,
    required this.systeme,
    required Stream<void> evenements,
    this.intervalle = const Duration(seconds: 15),
  }) {
    _abonnement = evenements.listen((_) => _bientot());
  }

  /// Commandes en attente d'action pour l'employé connecté.
  final Future<List<AttenteBloquante>> Function() aTraiter;
  final AlerteSysteme systeme;
  final Duration intervalle;

  late final StreamSubscription<void> _abonnement;
  Timer? _sondage;
  Timer? _differe;
  bool _auPremierPlan = true;
  bool _libere = false;

  /// Commandes déjà connues : en attente au moment de la mise en arrière-plan
  /// (leur sonnerie continue déjà) ou déjà signalées.
  final _connues = <String>{};

  bool get auPremierPlan => _auPremierPlan;

  /// À appeler à chaque changement d'état de l'application.
  Future<void> changerEtat(AppLifecycleState etat) async {
    if (_libere) return;
    final premierPlan = etat == AppLifecycleState.resumed;
    if (premierPlan == _auPremierPlan) return;
    _auPremierPlan = premierPlan;

    if (premierPlan) {
      _sondage?.cancel();
      _differe?.cancel();
      // L'écran bloquant a repris la main (son en boucle dans l'application).
      await systeme.retirerNotification();
      return;
    }
    // Départ en arrière-plan : ce qui attend déjà n'est pas une nouveauté.
    _connues
      ..clear()
      ..addAll((await _lire()).map((a) => a.id));
    _sondage?.cancel();
    _sondage = Timer.periodic(intervalle, (_) => verifier());
  }

  void _bientot() {
    if (_auPremierPlan || _libere) return;
    _differe?.cancel();
    _differe = Timer(const Duration(milliseconds: 300), verifier);
  }

  /// Contrôle immédiat (arrière-plan uniquement).
  Future<void> verifier() async {
    if (_auPremierPlan || _libere) return;
    final attentes = await _lire();
    if (_auPremierPlan || _libere) return;
    final nouvelles = attentes.where((a) => !_connues.contains(a.id)).toList();
    _connues
      ..clear()
      ..addAll(attentes.map((a) => a.id));
    if (nouvelles.isEmpty) return;
    final premiere = nouvelles.first;
    await systeme.alerter(
      son: premiere.son,
      titre: nouvelles.length == 1 ? premiere.titre : '${nouvelles.length} commandes à traiter',
      texte: premiere.texte,
    );
  }

  Future<List<AttenteBloquante>> _lire() async {
    try {
      return await aTraiter();
    } catch (e) {
      debugPrint('Veille : lecture impossible ($e)');
      return const [];
    }
  }

  Future<void> liberer() async {
    _libere = true;
    _sondage?.cancel();
    _differe?.cancel();
    await _abonnement.cancel();
  }
}

/// Active la veille pour les rôles qui ont un écran bloquant :
/// postes de préparation (nouvelle commande) et vendeurs (commande prête).
/// Surveillé à la racine de l'application.
final veilleCommandesProvider = Provider<void>((ref) {
  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session is! EmployeConnecte) return;
  final role = session.employe.role;
  final preparation = role == RoleEmploye.cuisine || role == RoleEmploye.brochettier;
  // Gérant compris : ses propres commandes prêtes sonnent aussi quand l'app
  // est en arrière-plan ou l'écran verrouillé (mesCommandesDuJour = les siennes).
  final vente = role == RoleEmploye.serveuse ||
      role == RoleEmploye.brochettier ||
      role == RoleEmploye.manager;
  // Tous les rôles reçoivent les appels d'équipe ; les commandes selon le rôle.

  final systeme = ref.read(alerteSystemeProvider);
  final cuisine = ref.read(cuisineRepositoryProvider);
  final commandes = ref.read(commandeRepositoryProvider);
  final appels = ref.read(appelsRepositoryProvider);
  final stock = ref.read(stockCuisineRepositoryProvider);
  final miseEnPlace = ref.read(miseEnPlaceRepositoryProvider);

  // Contrôle des stocks : lu au plus une fois par minute (calcul plus lourd).
  DateTime? stockLuLe;
  EtatStockCuisine? stockLu;
  Future<EtatStockCuisine?> etatStock() async {
    final maintenant = DateTime.now();
    if (stockLuLe == null || maintenant.difference(stockLuLe!) >= const Duration(minutes: 1)) {
      stockLuLe = maintenant;
      try {
        stockLu = await stock.etat();
      } catch (_) {
        stockLu = null; // base pas encore à jour (090) ou réseau : on réessaie plus tard
      }
    }
    return stockLu;
  }

  // Mise en place : lue au plus toutes les 30 s.
  DateTime? mepLuLe;
  EtatMiseEnPlace? mepLu;
  Future<EtatMiseEnPlace?> etatMep() async {
    final maintenant = DateTime.now();
    if (mepLuLe == null || maintenant.difference(mepLuLe!) >= const Duration(seconds: 30)) {
      mepLuLe = maintenant;
      try {
        mepLu = await miseEnPlace.etat();
      } catch (_) {
        mepLu = null; // base pas encore à jour (094) ou réseau : on réessaie plus tard
      }
    }
    return mepLu;
  }

  // Chaque source est lue séparément : une panne de l'une n'éteint pas les autres.
  Future<List<T>> sur<T>(Future<List<T>> Function() lecture) async {
    try {
      return await lecture();
    } catch (_) {
      return const [];
    }
  }

  Future<List<AttenteBloquante>> aTraiter() async => [
        if (preparation)
          for (final c in await sur(() async => (await cuisine.listerCommandes()).aAccepter))
            AttenteBloquante(
              id: 'p-${c.id}',
              son: SonAlerte.clocheCuisine,
              titre: 'Nouvelle commande${c.numero == null ? '' : ' N°${c.numero}'}',
              texte: 'Émise par ${c.emetteur} · à accepter',
            ),
        if (vente)
          for (final c in await sur(() async => commandesARecuperer(await commandes.mesCommandesDuJour())))
            AttenteBloquante(
              id: 'v-${c.id}',
              son: SonAlerte.carillonPret,
              titre: 'Commande${c.numero == null ? '' : ' N°${c.numero}'} prête',
              texte: 'À récupérer en cuisine',
            ),
        // Gérant / admin : un ingrédient signalé « pas assez » ou qui manque.
        if (role == RoleEmploye.manager || role == RoleEmploye.admin)
          if (await etatStock() case final e?)
            for (final i in e.ingredients.where((i) => i.statut == StatutStock.manque))
              AttenteBloquante(
                id: 'sm-${i.id}-${i.releveLe?.millisecondsSinceEpoch}',
                son: SonAlerte.carillonPret,
                titre: '📦 Stock cuisine : ${i.nom}',
                texte: i.texteVerdict,
              ),
        if (preparation)
          if (await etatMep() case final e?)
            for (final p in e.aTraiter)
              AttenteBloquante(
                id: 'mep-${p.cleAction}',
                son: SonAlerte.clocheCuisine,
                titre: '🌯 ${p.titreAction}',
                texte: p.doitRetirer
                    ? 'Préparés depuis plus de ${p.conservationMin} min'
                    : 'Mise en place : prêts à toaster pour les prochaines commandes',
              ),
        if (preparation)
          if (await etatStock() case final e? when e.aControler)
            AttenteBloquante(
              id: 's-${e.cleRappel}',
              son: SonAlerte.clocheCuisine,
              titre: '📦 ${e.titreRappel}',
              texte: 'Comptez : ${e.aRelever.map((i) => i.nom).join(', ')}',
            ),
        // Appels d'équipe non vus
        for (final a in await sur(() async => (await appels.mesAppels()).recus))
          AttenteBloquante(
            id: 'a-${a.id}',
            son: SonAlerte.carillonPret,
            titre: '🚨 Appel de ${a.correspondant}',
            texte: a.message,
          ),
      ];

  final veille = VeilleCommandes(
    aTraiter: aTraiter,
    systeme: systeme,
    // Canal temps réel dédié (nom unique : n'interfère pas avec ceux des écrans).
    evenements: _fusion([
      if (preparation || vente)
        suivreCommandesEtablissement(ref.read(supabaseClientProvider), session.restaurant.id),
      suivreTableEtablissement(ref.read(supabaseClientProvider), session.restaurant.id, table: 'appels'),
    ]).where((e) => e == EvenementTempsReel.changement),
  );
  final cycle = AppLifecycleListener(onStateChange: veille.changerEtat);
  systeme.demarrerVeille();

  ref.onDispose(() {
    cycle.dispose();
    veille.liberer();
    systeme.arreterVeille();
    systeme.finAlerte();
  });
});

/// Fusionne plusieurs flux d'événements temps réel en un seul.
Stream<EvenementTempsReel> _fusion(List<Stream<EvenementTempsReel>> flux) {
  late final StreamController<EvenementTempsReel> sortie;
  final abonnements = <StreamSubscription<EvenementTempsReel>>[];
  sortie = StreamController<EvenementTempsReel>(
    onListen: () {
      for (final f in flux) {
        abonnements.add(f.listen(sortie.add, onError: sortie.addError));
      }
    },
    onCancel: () async {
      for (final a in abonnements) {
        await a.cancel();
      }
    },
  );
  return sortie.stream;
}
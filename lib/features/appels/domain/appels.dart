import 'package:equatable/equatable.dart';

import '../../auth/domain/entities/role_employe.dart';
import '../../../shared/domain/evenement_temps_reel.dart';

/// Membre joignable (annuaire des appels).
class MembreAppel extends Equatable {
  const MembreAppel({
    required this.id,
    required this.nom,
    required this.role,
    required this.poste,
    required this.enService,
  });

  final String id;
  final String nom;
  final RoleEmploye role;

  /// Poste de préparation ('cuisine', 'grill'...) ou null.
  final String? poste;
  final bool enService;

  @override
  List<Object?> get props => [id, nom, role, poste, enService];
}

/// Catégories de destinataires, dans l'ordre d'affichage.
enum CategorieAppel {
  direction('Manager / Admin', '🧑‍💼'),
  cuisine('Cuisine', '🍳'),
  brochettier('Brochettier', '🍢'),
  serveuses('Serveuses', '💁‍♀️');

  const CategorieAppel(this.libelle, this.emoji);
  final String libelle;
  final String emoji;

  static CategorieAppel pour(RoleEmploye role) => switch (role) {
        RoleEmploye.manager || RoleEmploye.admin || RoleEmploye.inconnu => direction,
        RoleEmploye.cuisine => cuisine,
        RoleEmploye.brochettier => brochettier,
        RoleEmploye.serveuse => serveuses,
      };
}

/// Appel reçu ou envoyé.
class Appel extends Equatable {
  const Appel({
    required this.id,
    required this.message,
    required this.creeLe,
    required this.vuLe,
    required this.correspondantId,
    required this.correspondantNom,
    required this.correspondantRole,
  });

  final String id;
  final String message;
  final DateTime creeLe;
  final DateTime? vuLe;

  /// Expéditeur (appel reçu) ou destinataire (appel envoyé).
  final String correspondantId;
  final String correspondantNom;
  final RoleEmploye correspondantRole;

  bool get vu => vuLe != null;

  /// « Awa Serveuse (Service) ».
  String get correspondant => '$correspondantNom (${correspondantRole.libelle})';

  @override
  List<Object?> get props => [id, message, creeLe, vuLe, correspondantId];
}

class MesAppels extends Equatable {
  const MesAppels({this.recus = const [], this.envoyes = const []});

  /// Reçus non vus, du plus ancien au plus récent.
  final List<Appel> recus;

  /// Envoyés (2 dernières heures), du plus récent au plus ancien.
  final List<Appel> envoyes;

  @override
  List<Object?> get props => [recus, envoyes];
}

/// Suggestions de messages selon le rôle de l'expéditeur.
List<String> suggestionsAppel(RoleEmploye role) => switch (role) {
      RoleEmploye.serveuse => const [
          'Commande prête ?',
          'Besoin d’un coup de main en salle',
          'Manager demandé à la table',
          'Le client attend depuis longtemps',
        ],
      RoleEmploye.cuisine || RoleEmploye.brochettier => const [
          'Commande prête à emporter !',
          'Plus de stock sur un plat !',
          'Besoin de la serveuse d’urgence',
          'Manager demandé en cuisine',
        ],
      _ => const [
          'Stp viens dans la salle',
          'Rendez-vous au comptoir',
          'Attention au retard sur une table',
        ],
    };

/// Délai minimal entre deux appels vers la même personne (même règle côté serveur).
const delaiEntreAppels = Duration(seconds: 10);

/// Accès aux appels. Toutes les méthodes lèvent une `Failure` en cas d'erreur.
abstract interface class AppelsRepository {
  Future<List<MembreAppel>> annuaire();
  Future<void> envoyer(String destinataireId, String message);
  Future<MesAppels> mesAppels();
  Future<void> accuser(String appelId);

  /// Signale chaque nouvel appel ou accusé de réception (Supabase Realtime).
  Stream<EvenementTempsReel> suivre(String restaurantId);
}

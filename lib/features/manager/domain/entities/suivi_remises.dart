import 'package:equatable/equatable.dart';

int _int(Object? v) => (v as num?)?.round() ?? 0;
DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v as String)?.toLocal();

/// Où en est l'argent d'une commande encaissée par une serveuse.
enum EtatRemise {
  validee,
  enAttente,
  refusee,
  nonEnvoyee;

  static EtatRemise depuisCode(String? code) => switch (code) {
        'validee' => EtatRemise.validee,
        'en_attente' => EtatRemise.enAttente,
        'refusee' => EtatRemise.refusee,
        _ => EtatRemise.nonEnvoyee,
      };

  String get libelle => switch (this) {
        EtatRemise.validee => 'Reçu',
        EtatRemise.enAttente => 'En attente',
        EtatRemise.refusee => 'Refusée',
        EtatRemise.nonEnvoyee => 'Pas envoyée',
      };
}

/// Commande dont l'argent n'est pas encore marqué comme reçu.
class CommandeARemettre extends Equatable {
  const CommandeARemettre({
    required this.commandeId,
    this.numero,
    required this.agentNom,
    required this.total,
    this.modePaiement,
    required this.encaisseLe,
    required this.etat,
    this.demandeLe,
  });

  factory CommandeARemettre.depuisJson(Map<String, dynamic> j) => CommandeARemettre(
        commandeId: j['commande_id'] as String,
        numero: (j['numero'] as num?)?.toInt(),
        agentNom: (j['agent_nom'] as String?) ?? '—',
        total: _int(j['total']),
        modePaiement: j['mode_paiement'] as String?,
        encaisseLe: _date(j['encaisse_le']) ?? DateTime.now(),
        etat: EtatRemise.depuisCode(j['etat'] as String?),
        demandeLe: _date(j['demande_le']),
      );

  final String commandeId;
  final int? numero;
  final String agentNom;
  final int total;
  final String? modePaiement;
  final DateTime encaisseLe;
  final EtatRemise etat;

  /// Quand la serveuse l'a envoyée à la caisse (null si jamais envoyée).
  final DateTime? demandeLe;

  @override
  List<Object?> get props =>
      [commandeId, numero, agentNom, total, modePaiement, encaisseLe, etat, demandeLe];
}

/// L'argent d'une serveuse sur la journée de service.
class RemisesServeuse extends Equatable {
  const RemisesServeuse({
    required this.agentId,
    required this.nom,
    required this.nb,
    required this.total,
    required this.especes,
    required this.validee,
    required this.enAttente,
    required this.nbEnAttente,
    required this.refusee,
    required this.nbRefusee,
    required this.nonEnvoyee,
    required this.nbNonEnvoyee,
    required this.aRemettre,
    required this.commandes,
  });

  factory RemisesServeuse.depuisJson(Map<String, dynamic> j) => RemisesServeuse(
        agentId: j['agent_id'] as String,
        nom: (j['nom'] as String?) ?? '—',
        nb: _int(j['nb']),
        total: _int(j['total']),
        especes: _int(j['especes']),
        validee: _int(j['validee']),
        enAttente: _int(j['en_attente']),
        nbEnAttente: _int(j['nb_en_attente']),
        refusee: _int(j['refusee']),
        nbRefusee: _int(j['nb_refusee']),
        nonEnvoyee: _int(j['non_envoyee']),
        nbNonEnvoyee: _int(j['nb_non_envoyee']),
        aRemettre: _int(j['a_remettre']),
        commandes: [
          for (final c in (j['commandes'] as List<dynamic>? ?? const []))
            CommandeARemettre.depuisJson(Map<String, dynamic>.from(c as Map)),
        ],
      );

  final String agentId;
  final String nom;
  final int nb;

  /// Argent attendu : tout ce qu'elle a encaissé sur la journée.
  final int total;
  final int especes;

  /// Déjà marqué comme reçu par un manager.
  final int validee;
  final int enAttente;
  final int nbEnAttente;
  final int refusee;
  final int nbRefusee;
  final int nonEnvoyee;
  final int nbNonEnvoyee;

  /// Reste à remettre (attendu moins reçu).
  final int aRemettre;
  final List<CommandeARemettre> commandes;

  bool get aJour => aRemettre == 0;

  @override
  List<Object?> get props => [
        agentId, nom, nb, total, especes, validee, enAttente, nbEnAttente,
        refusee, nbRefusee, nonEnvoyee, nbNonEnvoyee, aRemettre, commandes,
      ];
}

/// Suivi des remises de caisse d'une journée de service (6 h -> 6 h).
class SuiviRemises extends Equatable {
  const SuiviRemises({
    required this.jour,
    required this.serveuses,
    required this.nbVentesManager,
    required this.totalVentesManager,
    required this.anciennes,
  });

  factory SuiviRemises.depuisJson(Map<String, dynamic> j) {
    final manager = Map<String, dynamic>.from(j['ventes_manager'] as Map? ?? const {});
    return SuiviRemises(
      jour: DateTime.parse(j['jour'] as String),
      serveuses: [
        for (final s in (j['serveuses'] as List<dynamic>? ?? const []))
          RemisesServeuse.depuisJson(Map<String, dynamic>.from(s as Map)),
      ],
      nbVentesManager: _int(manager['nb']),
      totalVentesManager: _int(manager['total']),
      anciennes: [
        for (final c in (j['anciennes'] as List<dynamic>? ?? const []))
          CommandeARemettre.depuisJson(Map<String, dynamic>.from(c as Map)),
      ],
    );
  }

  /// Journée de service (elle commence à 6 h, heure de Lomé).
  final DateTime jour;
  final List<RemisesServeuse> serveuses;

  /// Ventes encaissées par un manager : il a déjà l'argent.
  final int nbVentesManager;
  final int totalVentesManager;

  /// Les 30 jours précédents : argent encaissé par une serveuse et jamais reçu.
  final List<CommandeARemettre> anciennes;

  int get attendu => serveuses.fold(0, (s, x) => s + x.total);
  int get recu => serveuses.fold(0, (s, x) => s + x.validee);
  int get aRemettre => serveuses.fold(0, (s, x) => s + x.aRemettre);
  int get totalAnciennes => anciennes.fold(0, (s, x) => s + x.total);

  @override
  List<Object?> get props => [jour, serveuses, nbVentesManager, totalVentesManager, anciennes];
}

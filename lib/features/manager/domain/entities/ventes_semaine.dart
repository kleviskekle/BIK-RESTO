import 'package:equatable/equatable.dart';

int _int(Object? v) => (v as num?)?.round() ?? 0;

/// Ventes encaissées d'un jour de la semaine (RPC ventes_semaine, migration 089).
class VenteJour extends Equatable {
  const VenteJour({
    required this.jour,
    required this.caFcfa,
    required this.nbCommandes,
    this.caSemainePrecedente = 0,
    this.nbSemainePrecedente = 0,
  });

  factory VenteJour.depuisJson(Map<String, dynamic> j) => VenteJour(
        jour: DateTime.tryParse(j['jour'] as String? ?? '') ?? DateTime(2000),
        caFcfa: _int(j['ca_encaisse']),
        nbCommandes: _int(j['nb_encaissees']),
        caSemainePrecedente: _int(j['ca_semaine_precedente']),
        nbSemainePrecedente: _int(j['nb_semaine_precedente']),
      );

  /// Date du jour (heure de Lomé, sans heure).
  final DateTime jour;
  final int caFcfa;
  final int nbCommandes;

  /// Même jour, semaine précédente.
  final int caSemainePrecedente;
  final int nbSemainePrecedente;

  @override
  List<Object?> get props => [jour, caFcfa, nbCommandes, caSemainePrecedente, nbSemainePrecedente];
}

/// Semaine en cours, du lundi au dimanche.
class VentesSemaine extends Equatable {
  const VentesSemaine({required this.jours, required this.aujourdhui});

  factory VentesSemaine.depuisJson(Map<String, dynamic> j) => VentesSemaine(
        aujourdhui: DateTime.tryParse(j['aujourdhui'] as String? ?? '') ?? DateTime(2000),
        jours: ((j['jours'] as List?) ?? const [])
            .map((e) => VenteJour.depuisJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  final List<VenteJour> jours;
  final DateTime aujourdhui;

  /// Index (0 = lundi) du jour en cours dans [jours], -1 si absent.
  int get indexAujourdhui => jours.indexWhere((j) =>
      j.jour.year == aujourdhui.year && j.jour.month == aujourdhui.month && j.jour.day == aujourdhui.day);

  /// Plus grande valeur à afficher (semaine en cours et précédente), pour
  /// l'échelle des barres.
  int get caMax => jours.fold(0, (m, j) {
        final v = j.caFcfa > j.caSemainePrecedente ? j.caFcfa : j.caSemainePrecedente;
        return v > m ? v : m;
      });

  int get totalCa => jours.fold(0, (s, j) => s + j.caFcfa);
  int get totalCommandes => jours.fold(0, (s, j) => s + j.nbCommandes);

  @override
  List<Object?> get props => [jours, aujourdhui];
}

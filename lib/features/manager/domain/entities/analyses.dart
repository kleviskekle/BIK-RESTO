import 'package:equatable/equatable.dart';

/// Horizon temporel du module Analyses.
enum TypePeriode {
  aujourdhui('Aujourd’hui'),
  semaine('Cette semaine'),
  mois('Ce mois'),
  trimestre('Ce trimestre'),
  personnalisee('Personnalisé');

  const TypePeriode(this.libelle);
  final String libelle;
}

/// Période analysée : [debut] inclus, [fin] exclue (heure locale).
class PeriodeAnalyse extends Equatable {
  const PeriodeAnalyse(this.type, this.debut, this.fin);

  final TypePeriode type;
  final DateTime debut;
  final DateTime fin;

  /// Période prédéfinie contenant [maintenant] (semaine du lundi au dimanche,
  /// trimestre civil). Pour « Personnalisé », [du] et [au] sont des jours
  /// inclus.
  factory PeriodeAnalyse.pour(TypePeriode type, DateTime maintenant, {DateTime? du, DateTime? au}) {
    final jour = DateTime(maintenant.year, maintenant.month, maintenant.day);
    return switch (type) {
      TypePeriode.aujourdhui => PeriodeAnalyse(type, jour, jour.add(const Duration(days: 1))),
      TypePeriode.semaine => () {
          final lundi = jour.subtract(Duration(days: jour.weekday - DateTime.monday));
          return PeriodeAnalyse(type, lundi, DateTime(lundi.year, lundi.month, lundi.day + 7));
        }(),
      TypePeriode.mois =>
        PeriodeAnalyse(type, DateTime(jour.year, jour.month), DateTime(jour.year, jour.month + 1)),
      TypePeriode.trimestre => () {
          final premierMois = ((jour.month - 1) ~/ 3) * 3 + 1;
          return PeriodeAnalyse(type, DateTime(jour.year, premierMois), DateTime(jour.year, premierMois + 3));
        }(),
      TypePeriode.personnalisee => PeriodeAnalyse(
          type,
          DateTime((du ?? jour).year, (du ?? jour).month, (du ?? jour).day),
          DateTime((au ?? jour).year, (au ?? jour).month, (au ?? jour).day + 1),
        ),
    };
  }

  @override
  List<Object?> get props => [type, debut, fin];
}

class ProduitAnalyse extends Equatable {
  const ProduitAnalyse({required this.produit, required this.activite, required this.quantite, required this.ca});

  final String produit;
  final String activite;
  final int quantite;
  final int ca;

  @override
  List<Object?> get props => [produit, activite, quantite, ca];
}

class MembreAnalyse extends Equatable {
  const MembreAnalyse({required this.nom, required this.role, required this.nbCommandes, required this.ca});

  final String nom;
  final String? role;
  final int nbCommandes;
  final int ca;

  int get ticketMoyen => nbCommandes == 0 ? 0 : (ca / nbCommandes).round();

  @override
  List<Object?> get props => [nom, role, nbCommandes, ca];
}

/// Créneau de 30 min (heure locale de début).
class CreneauAnalyse extends Equatable {
  const CreneauAnalyse({required this.debut, required this.nb, required this.ca});

  final DateTime debut;
  final int nb;
  final int ca;

  @override
  List<Object?> get props => [debut, nb, ca];
}

class ModeAnalyse extends Equatable {
  const ModeAnalyse({required this.mode, required this.nb, required this.montant});

  /// Code de mode de paiement ('espece', 'mobile_money', 'carte'...).
  final String mode;
  final int nb;
  final int montant;

  @override
  List<Object?> get props => [mode, nb, montant];
}

class AnnulationAnalyse extends Equatable {
  const AnnulationAnalyse({
    required this.numero,
    required this.creeLe,
    required this.annuleeLe,
    required this.total,
    required this.motif,
    required this.annuleePar,
    required this.emetteur,
  });

  final int? numero;
  final DateTime creeLe;
  final DateTime? annuleeLe;
  final int total;
  final String? motif;

  /// Responsable de l'annulation (null : annulation antérieure à la migration 022).
  final String? annuleePar;
  final String? emetteur;

  @override
  List<Object?> get props => [numero, creeLe, annuleeLe, total, motif, annuleePar, emetteur];
}

class ZoneAnalyse extends Equatable {
  const ZoneAnalyse({required this.zone, required this.nb, required this.ca});

  final String zone;
  final int nb;
  final int ca;

  int get panierMoyen => nb == 0 ? 0 : (ca / nb).round();

  @override
  List<Object?> get props => [zone, nb, ca];
}

/// Affluence d'une demi-heure de la journée (tous jours de la période confondus).
class Affluence extends Equatable {
  const Affluence(this.demiHeure, this.nb, this.ca);

  /// 0 = 00h00–00h30, 26 = 13h00–13h30, 41 = 20h30–21h00...
  final int demiHeure;
  final int nb;
  final int ca;

  String get libelle => formaterDemiHeure(demiHeure);

  @override
  List<Object?> get props => [demiHeure, nb, ca];
}

/// 26 -> « 13h00 », 41 -> « 20h30 ».
String formaterDemiHeure(int demiHeure) =>
    '${(demiHeure ~/ 2).toString().padLeft(2, '0')}h${demiHeure.isOdd ? '30' : '00'}';

class Analyses extends Equatable {
  const Analyses({
    required this.nbCommandes,
    required this.ca,
    required this.encaisse,
    required this.nbAnnulees,
    required this.montantAnnule,
    required this.produits,
    required this.personnel,
    required this.creneaux,
    required this.modes,
    required this.annulations,
    required this.zones,
  });

  final int nbCommandes;
  final int ca;
  final int encaisse;
  final int nbAnnulees;
  final int montantAnnule;
  final List<ProduitAnalyse> produits;
  final List<MembreAnalyse> personnel;
  final List<CreneauAnalyse> creneaux;
  final List<ModeAnalyse> modes;
  final List<AnnulationAnalyse> annulations;
  final List<ZoneAnalyse> zones;

  int get ticketMoyen => nbCommandes == 0 ? 0 : (ca / nbCommandes).round();

  /// Nombre total d'articles vendus (base du « % du volume »).
  int get volumeTotal => produits.fold(0, (s, p) => s + p.quantite);

  double partVolume(ProduitAnalyse p) => volumeTotal == 0 ? 0 : p.quantite / volumeTotal;

  /// Podium global : les plus vendus en quantité (CA pour départager).
  List<ProduitAnalyse> topGlobal([int n = 10]) {
    final tries = [...produits]..sort((a, b) {
        final q = b.quantite.compareTo(a.quantite);
        return q != 0 ? q : b.ca.compareTo(a.ca);
      });
    return tries.take(n).toList();
  }

  /// Tops par activité (Fast-Food, Brochettes, Bar...), activités triées par volume.
  Map<String, List<ProduitAnalyse>> topParActivite([int n = 5]) {
    final groupes = <String, List<ProduitAnalyse>>{};
    for (final p in topGlobal(produits.length)) {
      groupes.putIfAbsent(p.activite, () => []).add(p);
    }
    final ordre = groupes.keys.toList()
      ..sort((a, b) => groupes[b]!.fold<int>(0, (s, p) => s + p.quantite).compareTo(
            groupes[a]!.fold<int>(0, (s, p) => s + p.quantite),
          ));
    return {for (final a in ordre) a: groupes[a]!.take(n).toList()};
  }

  /// Affluence par demi-heure de la journée (48 créneaux), heure locale.
  List<Affluence> affluence() {
    final nb = List<int>.filled(48, 0);
    final montants = List<int>.filled(48, 0);
    for (final c in creneaux) {
      final i = c.debut.hour * 2 + (c.debut.minute >= 30 ? 1 : 0);
      nb[i] += c.nb;
      montants[i] += c.ca;
    }
    return [for (var i = 0; i < 48; i++) Affluence(i, nb[i], montants[i])];
  }

  /// Heures de pointe : créneaux les plus fréquentés (hors créneaux vides).
  List<Affluence> pics([int n = 2]) {
    final tries = affluence().where((a) => a.nb > 0).toList()
      ..sort((a, b) {
        final c = b.nb.compareTo(a.nb);
        return c != 0 ? c : b.ca.compareTo(a.ca);
      });
    return tries.take(n).toList();
  }

  int get totalModes => modes.fold(0, (s, m) => s + m.montant);

  @override
  List<Object?> get props =>
      [nbCommandes, ca, encaisse, nbAnnulees, montantAnnule, produits, personnel, creneaux, modes, annulations, zones];
}

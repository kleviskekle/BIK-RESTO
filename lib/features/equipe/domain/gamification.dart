import 'package:equatable/equatable.dart';

import '../../../core/utils/fcfa.dart';
import '../../auth/domain/entities/role_employe.dart';

/// Progression du CA de l'équipe face aux objectifs (jour, semaine).
class ProgressionObjectifs extends Equatable {
  const ProgressionObjectifs({
    required this.objectifJour,
    required this.objectifSemaine,
    required this.primeEquipeJour,
    required this.caJour,
    required this.caSemaine,
  });

  final int objectifJour;
  final int objectifSemaine;

  /// Prime d'équipe débloquée quand l'objectif du jour est atteint (0 = aucune).
  final int primeEquipeJour;
  final int caJour;
  final int caSemaine;

  double get partJour => objectifJour <= 0 ? 0 : caJour / objectifJour;
  double get partSemaine => objectifSemaine <= 0 ? 0 : caSemaine / objectifSemaine;
  int get pourcentJour => (partJour * 100).floor();
  int get pourcentSemaine => (partSemaine * 100).floor();
  bool get objectifJourAtteint => objectifJour > 0 && caJour >= objectifJour;

  /// Message de motivation du jour.
  String get message {
    if (objectifJour <= 0) return '';
    if (objectifJourAtteint) {
      return primeEquipeJour > 0
          ? 'Objectif du jour atteint ! Prime d’équipe débloquée : ${Fcfa.formater(primeEquipeJour)} 🎉'
          : 'Objectif du jour atteint ! Bravo l’équipe 🎉';
    }
    final reste = Fcfa.formater(objectifJour - caJour);
    return primeEquipeJour > 0
        ? 'Plus que $reste pour débloquer la prime du jour ! 🔥'
        : 'Plus que $reste pour atteindre l’objectif du jour ! 🔥';
  }

  @override
  List<Object?> get props => [objectifJour, objectifSemaine, primeEquipeJour, caJour, caSemaine];
}

/// Réglages des objectifs, du challenge et des primes (manager / admin).
class ParametresJeu extends Equatable {
  const ParametresJeu({
    required this.objectifJour,
    required this.objectifSemaine,
    required this.primeEquipeJour,
    required this.activitesChallenge,
    required this.primeOr,
    required this.primeArgent,
    required this.primeBronze,
    required this.primeCategorie,
  });

  final int objectifJour;
  final int objectifSemaine;
  final int primeEquipeJour;

  /// Activités dont les ventes comptent comme « additionnelles » : (id, nom).
  final List<(String, String)> activitesChallenge;
  final int primeOr;
  final int primeArgent;
  final int primeBronze;
  final int primeCategorie;

  @override
  List<Object?> get props =>
      [objectifJour, objectifSemaine, primeEquipeJour, activitesChallenge, primeOr, primeArgent, primeBronze, primeCategorie];
}

class PerformanceVendeur extends Equatable {
  const PerformanceVendeur({
    required this.id,
    required this.nom,
    required this.role,
    required this.nbCommandes,
    required this.ca,
    required this.ventesAdditionnelles,
    required this.caAdditionnel,
  });

  final String id;
  final String nom;
  final RoleEmploye role;
  final int nbCommandes;
  final int ca;

  /// Quantité d'articles des activités challenge (score du classement).
  final int ventesAdditionnelles;
  final int caAdditionnel;

  @override
  List<Object?> get props => [id, nom, role, nbCommandes, ca, ventesAdditionnelles, caAdditionnel];
}

enum PeriodeChallenge {
  semaine('Cette semaine'),
  mois('Ce mois');

  const PeriodeChallenge(this.libelle);
  final String libelle;
}

class ChallengeEquipe extends Equatable {
  const ChallengeEquipe({required this.debut, required this.moiId, required this.classement});

  final DateTime debut;
  final String moiId;

  /// Trié par ventes additionnelles décroissantes.
  final List<PerformanceVendeur> classement;

  /// « Serveuse du mois » / leader de la période : 1re avec au moins une vente additionnelle.
  PerformanceVendeur? get leader =>
      classement.isNotEmpty && classement.first.ventesAdditionnelles > 0 ? classement.first : null;

  @override
  List<Object?> get props => [debut, moiId, classement];
}

class PrimeProposee extends Equatable {
  const PrimeProposee({required this.utilisateurId, required this.nom, required this.montant, required this.motif});

  final String utilisateurId;
  final String nom;
  final int montant;
  final String motif;

  PrimeProposee avecMontant(int m) => PrimeProposee(utilisateurId: utilisateurId, nom: nom, montant: m, motif: motif);

  @override
  List<Object?> get props => [utilisateurId, nom, montant, motif];
}

class PrimesMois extends Equatable {
  const PrimesMois({required this.mois, required this.suggestions, required this.validees});

  /// 'YYYY-MM'.
  final String mois;
  final List<PrimeProposee> suggestions;
  final List<PrimeProposee> validees;

  @override
  List<Object?> get props => [mois, suggestions, validees];
}

/// 'YYYY-MM' d'une date.
String moisDe(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

abstract interface class GamificationRepository {
  Future<ProgressionObjectifs> progression();
  Future<ParametresJeu> parametres();
  Future<void> definirParametres(ParametresJeu p);
  Future<ChallengeEquipe> challenge(PeriodeChallenge periode);
  Future<PrimesMois> primes(String mois);
  Future<void> validerPrimes(String mois, List<PrimeProposee> primes);
}

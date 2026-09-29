import 'package:equatable/equatable.dart';

import 'statut_commande.dart';
import 'type_commande.dart';

enum TypeAlerte {
  /// La cuisine a démarré la préparation (en_attente -> en_cuisine).
  enPreparation,

  /// La commande est prête à servir (-> prete).
  prete,
}

class AlerteCommande extends Equatable {
  const AlerteCommande({required this.id, required this.numero, required this.type, required this.alerte});

  final String id;
  final int? numero;
  final TypeCommande type;
  final TypeAlerte alerte;

  String get libelleNumero => numero == null ? 'Commande' : 'Commande n°$numero';

  @override
  List<Object?> get props => [id, numero, type, alerte];
}

/// État minimal d'une commande pour détecter ses changements de statut.
class EtatCommande {
  const EtatCommande(this.id, this.numero, this.type, this.statut);

  final String id;
  final int? numero;
  final TypeCommande type;
  final StatutCommande statut;
}

/// Compare chaque nouvelle liste de commandes (rafraîchie par le temps réel)
/// à la précédente et renvoie les alertes à déclencher.
///
/// - Premier appel : mémorise l'état sans alerter (pas de rafale à l'ouverture).
/// - Une commande nouvellement apparue n'alerte pas (c'est l'employé qui vient
///   de l'envoyer).
/// - en_attente -> en_cuisine : [TypeAlerte.enPreparation] ;
///   en_attente / en_cuisine -> prete : [TypeAlerte.prete].
class DetecteurTransitions {
  Map<String, StatutCommande>? _connus;

  List<AlerteCommande> analyser(Iterable<EtatCommande> commandes) {
    final avant = _connus;
    _connus = {for (final c in commandes) c.id: c.statut};
    if (avant == null) return const [];

    final alertes = <AlerteCommande>[];
    for (final c in commandes) {
      final precedent = avant[c.id];
      if (precedent == null || precedent == c.statut) continue;
      final alerte = switch ((precedent, c.statut)) {
        (StatutCommande.enAttente, StatutCommande.enCuisine) => TypeAlerte.enPreparation,
        (StatutCommande.enAttente || StatutCommande.enCuisine, StatutCommande.prete) => TypeAlerte.prete,
        _ => null,
      };
      if (alerte != null) {
        alertes.add(AlerteCommande(id: c.id, numero: c.numero, type: c.type, alerte: alerte));
      }
    }
    return alertes;
  }
}

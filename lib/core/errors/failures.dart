import 'package:equatable/equatable.dart';

/// Erreur métier affichable à l'utilisateur.
abstract class Failure extends Equatable implements Exception {
  const Failure(this.message);

  final String message;

  @override
  List<Object?> get props => [message];

  @override
  String toString() => message;
}

class ReseauFailure extends Failure {
  const ReseauFailure([super.message = 'Connexion impossible. Vérifiez le réseau.']);
}

class ServeurFailure extends Failure {
  const ServeurFailure([super.message = 'Erreur du serveur. Réessayez.']);
}

/// Numéro inconnu ou PIN faux : même message dans les deux cas (on ne révèle
/// pas quels numéros existent).
class IdentifiantsIncorrectsFailure extends Failure {
  const IdentifiantsIncorrectsFailure() : super('Numéro de téléphone ou code PIN incorrect.');
}

class CompteBloqueFailure extends Failure {
  const CompteBloqueFailure(this.secondesRestantes)
      : super('Trop de tentatives. Compte bloqué temporairement.');

  final int secondesRestantes;

  @override
  List<Object?> get props => [message, secondesRestantes];
}

/// La session employé a expiré ou a été fermée ailleurs : retour à l'écran PIN.
class SessionExpireeFailure extends Failure {
  const SessionExpireeFailure() : super('Session expirée. Reconnectez-vous.');
}

/// Refus métier renvoyé par une fonction SQL (`raise exception 'CODE'`).
class MetierFailure extends Failure {
  const MetierFailure(super.message);

  static const _messages = {
    'ROLE_INTERDIT': "Votre rôle ne permet pas cette action.",
    'PANIER_VIDE': 'La commande est vide.',
    'LIGNE_INVALIDE': 'Quantité invalide dans la commande.',
    'TYPE_COMMANDE_INVALIDE': 'Type de commande invalide.',
    'COMMANDE_INVALIDE': 'Commande invalide.',
    'PRODUIT_INDISPONIBLE': "Un produit n'est plus en vente. La carte a été actualisée.",
    'COMMANDE_INTROUVABLE': 'Commande introuvable.',
    'COMMANDE_CLOTUREE': 'Cette commande est déjà servie, payée ou annulée.',
    'COMMANDE_PAS_PRETE': "La commande n'est pas encore entièrement prête.",
    'STATUT_INVALIDE': 'Statut invalide.',
    'MOTIF_OBLIGATOIRE': "Indiquez le motif de l'annulation.",
    'COMMANDE_ENCAISSEE': 'Commande déjà encaissée : annulation impossible.',
    'COMMANDE_VERROUILLEE': 'Commande encaissée ou annulée : modification impossible.',
    'COMMANDE_ANNULEE': 'Cette commande est annulée.',
    'DEJA_ENCAISSEE': 'Cette commande est déjà encaissée.',
    'MODE_PAIEMENT_INVALIDE': 'Mode de paiement invalide.',
    'MONTANT_INVALIDE': 'Montant invalide.',
    'SOLDE_INSUFFISANT': 'Le montant dépasse ce qui reste à remettre.',
    'SESSION_INTROUVABLE': 'Caisse introuvable.',
    'SESSION_DEJA_CLOTUREE': 'Cette caisse est déjà clôturée.',
    'NOM_INVALIDE': 'Le nom doit contenir entre 2 et 100 caractères.',
    'PRIX_INVALIDE': 'Prix invalide (nombre entier de FCFA, supérieur à 0).',
    'STOCK_INVALIDE': 'Le stock ne peut pas être négatif.',
    'ACTIVITE_INVALIDE': 'Catégorie invalide.',
    'PRODUIT_EXISTE': 'Un article porte déjà ce nom dans cette catégorie.',
    'PRODUIT_INTROUVABLE': 'Article introuvable.',
    'IMAGE_INVALIDE': 'Image invalide : lien https://… ou chemin assets/… attendu.',
    'ETABLISSEMENT_INVALIDE': 'Établissement invalide.',
    'CATEGORIE_INVALIDE': 'Catégorie de charge invalide.',
    'LIBELLE_INVALIDE': 'Le libellé doit contenir entre 2 et 255 caractères.',
    'CHARGE_INTROUVABLE': 'Charge introuvable.',
    'PRENOM_INVALIDE': 'Indiquez le prénom (60 caractères maximum).',
    'NOM_FAMILLE_INVALIDE': 'Indiquez le nom (60 caractères maximum).',
    'ROLE_INVALIDE': 'Rôle invalide.',
    'TELEPHONE_INVALIDE': 'Le numéro de téléphone doit contenir 8 chiffres.',
    'TELEPHONE_EXISTE': 'Ce numéro de téléphone est déjà utilisé par un autre compte.',
    'PIN_INVALIDE': 'Le code PIN doit contenir 4 à 6 chiffres.',
    'UTILISATEUR_INTROUVABLE': 'Employé introuvable.',
    'MESSAGE_INVALIDE': 'Le message doit contenir 1 à 200 caractères.',
    'DESTINATAIRE_INVALIDE': 'Ce collègue n’est pas joignable.',
    'APPEL_TROP_RAPIDE': 'Patientez 10 secondes avant de rappeler la même personne.',
    'APPEL_INTROUVABLE': 'Appel introuvable.',
    'COMPTAGE_MANQUANT': 'Saisissez les espèces remises par chaque agent avant de clôturer.',
    'PERIODE_INVALIDE': 'Période invalide (fin après le début, 400 jours maximum).',
    'AUTO_MODIFICATION': 'Vous ne pouvez pas modifier ou désactiver votre propre compte ici.',
    'COMMANDE_NON_ENCAISSEE': "Cette commande n'est pas encaissée.",
    'REMISE_DEJA_VALIDEE': "L'argent de cette commande est déjà marqué comme reçu.",
    'ENCAISSEUR_INCONNU': "On ne sait pas qui a encaissé cette commande.",
    'ENCAISSEE_PAR_UN_MANAGER': 'Commande encaissée par un manager : pas de remise à faire.',
  };

  /// Convertit le message d'une exception SQL en `Failure`, ou `null`
  /// si ce n'est pas un code métier connu.
  static Failure? depuisCodeServeur(String message) {
    if (message == 'NON_CONNECTE') return const SessionExpireeFailure();
    if (message.startsWith('STOCK_INSUFFISANT:')) {
      final produit = message.substring('STOCK_INSUFFISANT:'.length);
      return MetierFailure('Stock insuffisant : $produit.');
    }
    if (message.startsWith('COMMANDES_NON_ENCAISSEES:')) {
      final n = message.substring('COMMANDES_NON_ENCAISSEES:'.length);
      return MetierFailure(
        'Clôture impossible : $n commande(s) de cette caisse ne sont ni encaissées ni annulées.',
      );
    }
    final texte = _messages[message];
    return texte == null ? null : MetierFailure(texte);
  }
}

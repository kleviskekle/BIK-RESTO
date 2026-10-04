import 'package:equatable/equatable.dart';

import '../../../auth/domain/entities/role_employe.dart';

class ArticleCatalogue extends Equatable {
  const ArticleCatalogue({
    this.id,
    required this.activiteId,
    required this.nom,
    required this.prix,
    this.prixAchat = 0,
    this.enVente = true,
    this.suiviStock = false,
    this.stock = 0,
    this.imageUrl,
    this.codeBarre,
  });

  /// URL (Supabase Storage…) ou chemin « assets/… » ; null = vignette par défaut.
  final String? imageUrl;

  /// Code-barres (EAN-8, EAN-13, QR…) ; null si non renseigné.
  final String? codeBarre;

  /// null pour un nouvel article.
  final String? id;
  final String activiteId;
  final String nom;

  /// Prix de vente (FCFA).
  final int prix;

  /// Prix d'achat (FCFA). 0 = non renseigné.
  final int prixAchat;

  final bool enVente;
  final bool suiviStock;
  final int stock;

  /// Bénéfice unitaire estimé.
  int get benefice => prix - prixAchat;

  /// Marge brute en % (0 si prix nul).
  int get margePct => prix > 0 ? ((benefice / prix) * 100).round() : 0;

  @override
  List<Object?> get props => [id, activiteId, nom, prix, prixAchat, enVente, suiviStock, stock, imageUrl, codeBarre];
}

class ActiviteCatalogue extends Equatable {
  const ActiviteCatalogue({
    required this.id,
    required this.nom,
    required this.poste,
    required this.visibleService,
    required this.articles,
    this.icone = '🍽️',
    this.couleur = '#607D8B',
  });

  final String id;
  final String nom;

  /// 'cuisine' | 'bar' | 'glacier' | 'grill' | 'aucun'
  final String poste;
  final bool visibleService;
  final List<ArticleCatalogue> articles;

  /// Emoji affiché dans l'interface.
  final String icone;

  /// Couleur d'accent au format hex (ex. '#FF5722').
  final String couleur;

  String get libellePoste => switch (poste) {
        'cuisine' => 'préparé en cuisine',
        'bar' => 'préparé au bar',
        'glacier' => 'préparé au glacier',
        'grill' => 'préparé par le brochettier',
        _ => 'sans préparation',
      };

  @override
  List<Object?> get props => [id, nom, poste, visibleService, articles, icone, couleur];
}

/// Saisie du formulaire « catégorie » (création si [id] est null).
class FicheActivite extends Equatable {
  const FicheActivite({
    this.id,
    required this.nom,
    required this.poste,
    required this.visibleService,
    required this.icone,
    required this.couleur,
  });

  final String? id;
  final String nom;

  /// 'cuisine' | 'bar' | 'glacier' | 'grill' | 'aucun'
  final String poste;
  final bool visibleService;
  final String icone;
  final String couleur;

  @override
  List<Object?> get props => [id, nom, poste, visibleService, icone, couleur];
}

class MembrePersonnel extends Equatable {
  const MembrePersonnel({
    required this.id,
    required this.nom,
    required this.role,
    required this.poste,
    required this.actif,
    required this.enServiceDepuis,
    required this.caisseOuverte,
    this.prenom = '',
    this.nomFamille = '',
    this.telephone,
    this.aPin = true,
    this.modifiable = false,
  });

  final String id;

  /// Nom affiché (« Prénom Nom »).
  final String nom;
  final RoleEmploye role;

  /// Poste de préparation reçu ('cuisine', 'bar', 'grill') ou null.
  final String? poste;
  final bool actif;
  final DateTime? enServiceDepuis;
  final bool caisseOuverte;
  final String prenom;
  final String nomFamille;

  /// Numéro de connexion (chiffres uniquement) ; null = ne peut pas se connecter.
  final String? telephone;
  final bool aPin;

  /// Le gestionnaire connecté peut modifier ce compte (règles du serveur).
  final bool modifiable;

  bool get enService => enServiceDepuis != null;

  @override
  List<Object?> get props =>
      [id, nom, role, poste, actif, enServiceDepuis, caisseOuverte, prenom, nomFamille, telephone, aPin, modifiable];
}

/// Saisie du formulaire « employé » (création si [id] est null).
class FicheUtilisateur extends Equatable {
  const FicheUtilisateur({
    this.id,
    required this.prenom,
    required this.nom,
    required this.role,
    required this.telephone,
    this.pin,
  });

  final String? id;
  final String prenom;
  final String nom;
  final RoleEmploye role;
  final String telephone;

  /// Obligatoire à la création ; à la modification, null = inchangé.
  final String? pin;

  @override
  List<Object?> get props => [id, prenom, nom, role, telephone, pin];
}

class ArticleBilan extends Equatable {
  const ArticleBilan({
    required this.produit,
    required this.quantite,
    required this.montant,
    required this.suiviStock,
    required this.stock,
    required this.enVente,
  });

  final String produit;
  final int quantite;
  final int montant;
  final bool suiviStock;
  final int stock;
  final bool enVente;

  /// Stock bas : moins de 5 unités restantes.
  bool get stockBas => suiviStock && stock < 5;

  @override
  List<Object?> get props => [produit, quantite, montant, suiviStock, stock, enVente];
}

/// Bilan du jour d'un poste de préparation (ex. Brochettes).
class BilanPoste extends Equatable {
  const BilanPoste({
    required this.activites,
    required this.caVendu,
    required this.caEncaisse,
    required this.nbArticles,
    required this.articles,
  });

  final List<String> activites;
  final int caVendu;
  final int caEncaisse;
  final int nbArticles;
  final List<ArticleBilan> articles;

  @override
  List<Object?> get props => [activites, caVendu, caEncaisse, nbArticles, articles];
}

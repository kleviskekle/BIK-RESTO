import 'package:equatable/equatable.dart';

import 'produit.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

class LignePanier extends Equatable {
  const LignePanier(this.produit, this.quantite);

  final Produit produit;
  final int quantite;

  int get sousTotal => produit.prix * quantite;

  @override
  List<Object?> get props => [produit, quantite];
}

/// Combiné accepté depuis une suggestion (aucune remise client : prix
/// normal). La commission combo n'est due que si tous ses articles sont
/// encore au panier à l'envoi.
class ComboPanier extends Equatable {
  const ComboPanier({required this.groupe, required this.produitIds});

  final String groupe;
  final List<String> produitIds;

  @override
  List<Object?> get props => [groupe, produitIds];
}

/// Commande en cours de saisie (immuable).
///
/// [idCommande] est généré à la création du panier et conservé jusqu'à
/// l'envoi réussi : un renvoi après coupure réseau ne crée pas de doublon.
class Panier extends Equatable {
  const Panier({
    required this.idCommande,
    this.type = TypeCommande.surPlace,
    this.lignes = const [],
    this.combos = const [],
  });

  final String idCommande;
  final TypeCommande type;

  /// Dans l'ordre d'ajout.
  final List<LignePanier> lignes;

  /// Combinés acceptés depuis les suggestions.
  final List<ComboPanier> combos;

  bool get estVide => lignes.isEmpty;

  int get nbArticles => lignes.fold(0, (n, l) => n + l.quantite);

  /// Combinés encore complets (tous leurs articles au panier).
  List<ComboPanier> get combosComplets => [
        for (final c in combos)
          if (c.produitIds.every((id) => quantiteDe(id) > 0)) c,
      ];

  int get total => lignes.fold(0, (t, l) => t + l.sousTotal);

  /// Uniquement des articles sans préparation (Bar, Glacier...) : vente
  /// directe au comptoir, encaissée tout de suite (même règle côté serveur).
  bool get venteDirecte => lignes.isNotEmpty && lignes.every((l) => l.produit.sansPreparation);

  int quantiteDe(String produitId) {
    for (final l in lignes) {
      if (l.produit.id == produitId) return l.quantite;
    }
    return 0;
  }

  /// Ajoute une unité, sans dépasser le stock disponible.
  Panier ajouter(Produit produit) {
    final actuelle = quantiteDe(produit.id);
    final max = produit.quantiteMax;
    if (!produit.disponible || (max != null && actuelle >= max)) return this;
    return _avecQuantite(produit, actuelle + 1);
  }

  /// Retire une unité (supprime la ligne à zéro).
  Panier retirer(String produitId) {
    final ligne = lignes.where((l) => l.produit.id == produitId).firstOrNull;
    if (ligne == null) return this;
    return _avecQuantite(ligne.produit, ligne.quantite - 1);
  }

  Panier supprimerLigne(String produitId) =>
      _copier(lignes: lignes.where((l) => l.produit.id != produitId).toList());

  Panier avecType(TypeCommande type) => _copier(type: type);

  Panier avecCombo(ComboPanier combo) => _copier(combos: [...combos, combo]);

  /// Nouveau panier vide pour la commande suivante (on garde le type).
  Panier suivant(String nouvelIdCommande) => Panier(idCommande: nouvelIdCommande, type: type);

  Panier _avecQuantite(Produit produit, int quantite) {
    final existe = lignes.any((l) => l.produit.id == produit.id);
    final List<LignePanier> nouvelles;
    if (quantite <= 0) {
      nouvelles = lignes.where((l) => l.produit.id != produit.id).toList();
    } else if (existe) {
      nouvelles = [
        for (final l in lignes) l.produit.id == produit.id ? LignePanier(produit, quantite) : l,
      ];
    } else {
      nouvelles = [...lignes, LignePanier(produit, quantite)];
    }
    return _copier(lignes: nouvelles);
  }

  Panier _copier({TypeCommande? type, List<LignePanier>? lignes, List<ComboPanier>? combos}) => Panier(
        idCommande: idCommande,
        type: type ?? this.type,
        lignes: lignes ?? this.lignes,
        combos: combos ?? this.combos,
      );

  @override
  List<Object?> get props => [idCommande, type, lignes, combos];
}

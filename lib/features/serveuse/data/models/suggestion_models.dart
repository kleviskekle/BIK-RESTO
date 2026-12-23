import '../../domain/entities/menu_du_moment.dart';
import '../../domain/entities/suggestion.dart';
import '../../domain/entities/wallet.dart';

int _fcfa(Object? v) => (v as num? ?? 0).round();

abstract final class SuggestionModels {
  /// Parse le JSONB renvoyé par la RPC `suggestion_produits`.
  static ResultatMoteurSuggestion resultatDepuisJson(Object? raw) {
    if (raw == null) return ResultatMoteurSuggestion.aucune;
    final j = Map<String, dynamic>.from(raw as Map);
    if (j['controle'] == true) return ResultatMoteurSuggestion.controle;
    return ResultatMoteurSuggestion(suggestion: suggestionDepuisJson(j));
  }

  /// Renvoie null si la RPC n'a renvoyé aucune suggestion.
  static SuggestionProduit? suggestionDepuisJson(Object? raw) {
    if (raw == null) return null;
    final j = Map<String, dynamic>.from(raw as Map);
    if (j['produit'] == null) return null;
    final p = Map<String, dynamic>.from(j['produit'] as Map);
    final combo = _combo(j['combo']);
    return SuggestionProduit(
      produitId: p['id'] as String,
      nom: p['nom'] as String,
      prix: _fcfa(p['prix']),
      activiteId: p['activite_id'] as String,
      activiteNom: p['activite_nom'] as String,
      imageUrl: p['image_url'] as String?,
      raisonLabel: j['raison_label'] as String? ?? 'Proposé avec votre commande',
      source: _source(j['source'] as String?),
      regleId: j['regle_id'] as String?,
      commissionPercent: (j['commission_percent'] as num? ?? 0).toDouble(),
      commissionMontantFcfa: _fcfa(j['commission_montant_cfa']),
      comboItem: _comboItem(j['combo_item']) ??
          (combo != null && combo.items.length >= 2 ? combo.items[1] : null),
      famille: familleDepuisCode(j['famille'] as String?),
      declencheurId: j['declencheur_id'] as String?,
      declencheurNom: j['declencheur_nom'] as String?,
      declencheurFamille: familleDepuisCode(j['declencheur_famille'] as String?),
      contexte: contexteDepuisCode(j['contexte'] as String?),
      tauxConversionPercent: _fcfa(j['taux_conversion_percent']),
      boostMotif: j['boost_motif'] as String?,
      combo: combo,
    );
  }

  static SuggestionCombo? _combo(Object? raw) {
    if (raw == null) return null;
    final c = Map<String, dynamic>.from(raw as Map);
    final items = [
      for (final i in (c['items'] as List<dynamic>? ?? const []))
        _itemCombo(Map<String, dynamic>.from(i as Map)),
    ];
    if (items.isEmpty) return null;
    return SuggestionCombo(
      items: items,
      repasComplet: c['type'] == 'repas_complet',
      prixTotal: _fcfa(c['prix_total']),
      commissionFcfa: _fcfa(c['commission_cfa']),
      tauxConversionPercent: _fcfa(c['taux_conversion_percent']),
    );
  }

  static SuggestionComboItem _itemCombo(Map<String, dynamic> i) => SuggestionComboItem(
        produitId: i['produit_id'] as String,
        nom: i['nom'] as String,
        prix: _fcfa(i['prix']),
        famille: familleDepuisCode(i['famille'] as String?),
      );

  static SuggestionComboItem? _comboItem(Object? raw) {
    if (raw == null) return null;
    final c = Map<String, dynamic>.from(raw as Map);
    return SuggestionComboItem(
      produitId: c['produit_id'] as String,
      nom: c['nom'] as String,
      prix: _fcfa(c['prix']),
    );
  }

  static SuggestionSource _source(String? s) => switch (s) {
        'regle' => SuggestionSource.regle,
        'frequence' => SuggestionSource.frequence,
        'intelligent' => SuggestionSource.intelligent,
        'fallback' => SuggestionSource.fallback,
        'combo' => SuggestionSource.combo,
        _ => SuggestionSource.categorie,
      };

  static WalletTransaction transactionDepuisJson(Map<String, dynamic> j) => WalletTransaction(
        id: j['id'] as String,
        type: _typeTransaction(j['type'] as String?),
        montantFcfa: _fcfa(j['montant_cfa']),
        description: j['description'] as String? ?? '',
        creeLe: DateTime.parse(j['cree_le'] as String).toLocal(),
        commandeId: j['commande_id'] as String?,
      );

  static WalletTransactionType _typeTransaction(String? s) => switch (s) {
        'retrait' => WalletTransactionType.retrait,
        'ajustement' => WalletTransactionType.ajustement,
        'extourne' => WalletTransactionType.extourne,
        _ => WalletTransactionType.commission,
      };

  static WalletSolde walletDepuisJson(Map<String, dynamic> j) => WalletSolde(
        solde: _fcfa(j['solde']),
        transactions: [
          for (final t in (j['transactions'] as List<dynamic>? ?? const []))
            transactionDepuisJson(Map<String, dynamic>.from(t as Map)),
        ],
        crediteJourFcfa: j.containsKey('credite_jour_cfa') ? _fcfa(j['credite_jour_cfa']) : null,
        nbVentesJour: _fcfa(j['nb_ventes_jour']),
        enAttenteFcfa: _fcfa(j['en_attente_cfa']),
        nbEnAttente: _fcfa(j['nb_en_attente']),
        objectifJourFcfa: _fcfa(j['objectif_jour_cfa']),
        commissionMoyenneFcfa: _fcfa(j['commission_moyenne_cfa']),
        ventesRestantes: _fcfa(j['ventes_restantes']),
      );

  static List<MenuDuMoment> menusDepuisJson(Object? raw) {
    ArticleVisuel article(Map<String, dynamic> m) => ArticleVisuel(
          produitId: '${m['produit_id']}',
          nom: '${m['nom'] ?? ''}',
          prix: _fcfa(m['prix']),
          imageUrl: (m['image_url'] as String?)?.trim().isEmpty ?? true ? null : m['image_url'] as String,
          famille: familleDepuisCode(m['famille'] as String?),
          activiteNom: (m['activite_nom'] as String?)?.trim(),
        );
    GenreMenu? genre(Object? g) => switch (g) {
          'duo' => GenreMenu.duo,
          'biere' => GenreMenu.biere,
          'boisson' => GenreMenu.boisson,
          'dessert' => GenreMenu.dessert,
          'trio' => GenreMenu.trio,
          _ => null,
        };
    return [
      for (final e in (raw as List?) ?? const [])
        () {
          final m = Map<String, dynamic>.from(e as Map);
          return MenuDuMoment(
            plat: article(Map<String, dynamic>.from(m['plat'] as Map)),
            items: [
              for (final i in (m['items'] as List?) ?? const [])
                article(Map<String, dynamic>.from(i as Map)),
            ],
            repasComplet: m['type'] == 'repas_complet',
            prixMenu: _fcfa(m['prix_menu']),
            commissionFcfa: _fcfa(m['commission_cfa']),
            tauxConversionPercent: _fcfa(m['taux_conversion_percent']),
            genre: genre(m['genre']),
            titre: m['titre'] as String?,
            mode: switch (m['mode']) {
              'sur_place' => ModeMenu.surPlace,
              'emporter' => ModeMenu.emporter,
              _ => null,
            },
          );
        }(),
    ].where((m) => m.items.isNotEmpty).toList();
  }
}

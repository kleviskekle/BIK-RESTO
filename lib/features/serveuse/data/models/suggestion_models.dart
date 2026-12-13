import '../../domain/entities/suggestion.dart';
import '../../domain/entities/wallet.dart';

int _fcfa(Object? v) => (v as num? ?? 0).round();

abstract final class SuggestionModels {
  /// Parse le JSONB renvoyé par la RPC `suggestion_produits`.
  /// Renvoie null si la RPC n'a renvoyé aucune suggestion.
  static SuggestionProduit? suggestionDepuisJson(Object? raw) {
    if (raw == null) return null;
    final j = Map<String, dynamic>.from(raw as Map);
    final p = Map<String, dynamic>.from(j['produit'] as Map? ?? {});
    return SuggestionProduit(
      produitId: p['id'] as String,
      nom: p['nom'] as String,
      prix: _fcfa(p['prix']),
      activiteId: p['activite_id'] as String,
      activiteNom: p['activite_nom'] as String,
      imageUrl: p['image_url'] as String?,
      raisonLabel:
          j['raison_label'] as String? ?? 'Proposé avec votre commande',
      source: _source(j['source'] as String?),
      regleId: j['regle_id'] as String?,
      commissionPercent:
          (j['commission_percent'] as num? ?? 0).toDouble(),
      commissionMontantFcfa: _fcfa(j['commission_montant_cfa']),
      comboItem: _comboItem(j['combo_item']),
    );
  }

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
        'regle'       => SuggestionSource.regle,
        'frequence'   => SuggestionSource.frequence,
        'intelligent' => SuggestionSource.intelligent,
        'fallback'    => SuggestionSource.fallback,
        _             => SuggestionSource.categorie,
      };

  static WalletTransaction transactionDepuisJson(Map<String, dynamic> j) =>
      WalletTransaction(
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
        _ => WalletTransactionType.commission,
      };

  static WalletSolde walletDepuisJson(Map<String, dynamic> j) => WalletSolde(
        solde: _fcfa(j['solde']),
        transactions: [
          for (final t
              in (j['transactions'] as List<dynamic>? ?? const [])
                  .cast<Map<String, dynamic>>())
            transactionDepuisJson(t),
        ],
      );
}

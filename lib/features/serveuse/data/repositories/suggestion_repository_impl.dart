import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/suggestion.dart';
import '../../domain/entities/wallet.dart';
import '../../domain/repositories/suggestion_repository.dart';
import '../datasources/suggestion_remote_datasource.dart';
import '../models/suggestion_models.dart';

class SuggestionRepositoryImpl implements SuggestionRepository {
  const SuggestionRepositoryImpl(this._remote);

  final SuggestionRemoteDataSource _remote;

  @override
  Future<SuggestionProduit?> suggererProduit(List<String> produitIds) =>
      executerRequete(() async {
        final raw = await _remote.suggererProduit(produitIds);
        return SuggestionModels.suggestionDepuisJson(raw);
      });

  @override
  Future<void> enregistrerSuggestion({
    required String commandeId,
    required String produitId,
    String? regleId,
    required double commissionPercent,
    required int commissionMontantFcfa,
  }) =>
      executerRequete(() => _remote.enregistrerSuggestion(
            commandeId: commandeId,
            produitId: produitId,
            regleId: regleId,
            commissionPercent: commissionPercent,
            commissionMontantFcfa: commissionMontantFcfa,
          ));

  @override
  Future<void> crediterCommissions(String commandeId) =>
      executerRequete(() => _remote.crediterCommissions(commandeId));

  @override
  Future<WalletSolde> monWallet() =>
      executerRequete(() async {
        final raw = await _remote.monWallet();
        return SuggestionModels.walletDepuisJson(raw);
      });

  @override
  Future<void> enregistrerEvenement({
    required String type,
    required String produitId,
    String? regleId,
  }) =>
      executerRequete(() => _remote.enregistrerEvenement(
            type: type,
            produitId: produitId,
            regleId: regleId,
          ));
}

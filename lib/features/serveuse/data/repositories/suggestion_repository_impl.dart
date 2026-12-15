import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/menu_du_moment.dart';
import '../../domain/entities/suggestion.dart';
import '../../domain/entities/wallet.dart';
import '../../domain/repositories/suggestion_repository.dart';
import '../datasources/suggestion_remote_datasource.dart';
import '../models/suggestion_models.dart';

class SuggestionRepositoryImpl implements SuggestionRepository {
  const SuggestionRepositoryImpl(this._remote);

  final SuggestionRemoteDataSource _remote;

  @override
  Future<ResultatMoteurSuggestion> suggererProduit(List<String> produitIds, {String? commandeId}) =>
      executerRequete(() async {
        final raw = await _remote.suggererProduit(produitIds, commandeId: commandeId);
        return SuggestionModels.resultatDepuisJson(raw);
      });

  @override
  Future<void> enregistrerSuggestions({
    required String commandeId,
    required List<SuggestionAcceptee> acceptees,
  }) async {
    if (acceptees.isEmpty) return;
    await executerRequete(() => _remote.enregistrerSuggestions(
          commandeId: commandeId,
          items: [for (final a in acceptees) a.versJson()],
        ));
  }

  @override
  Future<void> crediterCommissions(String commandeId) =>
      executerRequete(() => _remote.crediterCommissions(commandeId));

  @override
  Future<List<MenuDuMoment>> menusDuMoment() => executerRequete(
      () async => SuggestionModels.menusDepuisJson(await _remote.menusDuMoment()));

  @override
  Future<WalletSolde> monWallet() => executerRequete(() async {
        final raw = await _remote.monWallet();
        return SuggestionModels.walletDepuisJson(raw);
      });

  @override
  Future<void> enregistrerEvenement({
    required String type,
    required String produitId,
    String? regleId,
    String? declencheurId,
    String? commandeId,
    bool estCombo = false,
  }) =>
      executerRequete(() => _remote.enregistrerEvenement(
            type: type,
            produitId: produitId,
            regleId: regleId,
            declencheurId: declencheurId,
            commandeId: commandeId,
            estCombo: estCombo,
          ));
}

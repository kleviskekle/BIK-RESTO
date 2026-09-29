import '../../../../core/errors/executer_requete.dart';
import '../../domain/entities/commande_cuisine.dart';
import '../../domain/repositories/cuisine_repository.dart';
import '../datasources/cuisine_remote_datasource.dart';
import '../datasources/postes_local_datasource.dart';
import '../models/commande_cuisine_model.dart';

class CuisineRepositoryImpl implements CuisineRepository {
  const CuisineRepositoryImpl({
    required CuisineRemoteDataSource remote,
    required PostesLocalDataSource local,
  })  : _remote = remote,
        _local = local;

  final CuisineRemoteDataSource _remote;
  final PostesLocalDataSource _local;

  @override
  Future<TableauCuisine> listerCommandes() => executerRequete(() async {
        return CommandeCuisineModel.tableauDepuisJson(await _remote.commandesCuisine());
      });

  @override
  Future<List<CommandeCuisine>> listerHistorique() => executerRequete(
      () async => CommandeCuisineModel.tableauDepuisJson(await _remote.historiqueCuisine()).commandes);

  @override
  Future<List<Activite>> listerActivites() => executerRequete(() async {
        final lignes = await _remote.listerActivites();
        return [for (final a in lignes) Activite(a['id'] as String, a['nom'] as String)];
      });

  @override
  Future<void> changerStatutLignes(String commandeId, StatutCuisine statut, [List<String>? lignes]) =>
      executerRequete(() => _remote.majStatut(commandeId, statut.code, lignes));

  @override
  Future<void> marquerServie(String commandeId) =>
      executerRequete(() => _remote.majStatut(commandeId, 'servie'));

  @override
  Stream<EvenementTempsReel> suivreChangements(String restaurantId) => _remote.suivreCommandes(restaurantId);

  @override
  Set<String> postesAppareil() => _local.lire();

  @override
  Future<void> definirPostesAppareil(Set<String> activites) => _local.ecrire(activites);
}

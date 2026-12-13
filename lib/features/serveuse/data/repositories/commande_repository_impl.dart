import 'package:resto_manager/shared/domain/evenement_temps_reel.dart';
import 'package:resto_manager/shared/domain/mode_paiement.dart';

import '../../../../core/errors/executer_requete.dart';
import '../../../../core/utils/emojis_produits.dart';
import '../../domain/entities/commande.dart';
import '../../domain/entities/panier.dart';
import '../../domain/entities/produit.dart';
import '../../domain/repositories/commande_repository.dart';
import '../datasources/commande_remote_datasource.dart';
import '../models/commande_models.dart';

class CommandeRepositoryImpl implements CommandeRepository {
  const CommandeRepositoryImpl(this._remote);

  final CommandeRemoteDataSource _remote;

  @override
  Future<List<Produit>> listerProduits() => executerRequete(() async {
        final lignes = await _remote.listerProduits();
        // Ordre alphabétique par catégorie, sans tenir compte de l'émoji (« 🍕 Pizza » à P).
        final ordreActivites = <String, int>{};
        final produits = lignes.map(ProduitModel.depuisJson).toList();
        for (final p in produits) {
          ordreActivites.putIfAbsent(p.activiteId, () => ordreActivites.length);
        }
        return produits
          ..sort((a, b) {
            final c = ordreActivites[a.activiteId]!.compareTo(ordreActivites[b.activiteId]!);
            return c != 0 ? c : cleTriNom(a.nom).compareTo(cleTriNom(b.nom));
          });
      });

  @override
  Future<CommandeCreee> envoyerCommande(Panier panier, {ModePaiement? modePaiement}) => executerRequete(() async {
        final json = await _remote.creerCommande(
          commandeId: panier.idCommande,
          typeCommande: panier.type.code,
          numTable: '', // pas de numéro de table
          modePaiement: modePaiement?.code,

          lignes: [
            for (final l in panier.lignes) {'produit_id': l.produit.id, 'quantite': l.quantite},
          ],
        );
        return CommandeModel.creeeDepuisJson(json);
      });

  @override
  Future<List<CommandeResume>> mesCommandesDuJour({int heures = 48}) => executerRequete(() async {
        final lignes = await _remote.mesCommandesDuJour(heures: heures);
        return lignes.map(CommandeModel.resumeDepuisJson).toList();
      });

  @override
  Future<void> confirmerRecuperation(String commandeId, ModePaiement mode) =>
      executerRequete(() => _remote.confirmerRecuperation(commandeId, mode.code));

  @override
  Future<void> encaisserCommande(String commandeId, ModePaiement mode) =>
      executerRequete(() => _remote.encaisserCommande(commandeId, mode.code));

  @override
  Stream<EvenementTempsReel> suivreMesCommandes(String restaurantId) =>
      _remote.suivreMesCommandes(restaurantId);

  @override
  Future<void> demanderRemiseCaisse(String commandeId, int montant) =>
      executerRequete(() => _remote.demanderRemiseCaisse(commandeId, montant));
}

import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/features/cuisine/data/models/commande_cuisine_model.dart';
import 'package:resto_manager/features/cuisine/domain/entities/commande_cuisine.dart';
import 'package:resto_manager/shared/domain/statut_commande.dart';
import 'package:resto_manager/shared/domain/type_commande.dart';

LigneCuisine _ligne(String id, String activite, [StatutCuisine s = StatutCuisine.enAttente]) =>
    LigneCuisine(id: id, produit: id, activiteId: activite, activite: activite, quantite: 1, statut: s);

CommandeCuisine _commande(List<LigneCuisine> lignes) => CommandeCuisine(
      id: 'c1',
      numero: 1,
      type: TypeCommande.surPlace,
      numTable: '4',
      statut: CommandeCuisine.statutCommandeDe(lignes),
      creeLe: DateTime(2026, 9, 27, 12),
      serveuse: 'Awa',
      lignes: lignes,
    );

void main() {
  // Commande mixte : un burger (Fast-Food) et un coca (Bar)
  final mixte = _commande([_ligne('burger', 'ff'), _ligne('coca', 'bar')]);

  group('Statut de la commande (même règle que maj_statut_cuisine)', () {
    test('tout en attente -> en_attente', () {
      expect(mixte.statut, StatutCommande.enAttente);
    });

    test('une ligne entamée -> en_cuisine', () {
      final c = mixte.avecStatutLignes(StatutCuisine.enPreparation, ['burger']);
      expect(c.statut, StatutCommande.enCuisine);
    });

    test('une seule ligne prête ne suffit pas', () {
      final c = mixte.avecStatutLignes(StatutCuisine.prete, ['burger']);
      expect(c.statut, StatutCommande.enCuisine);
      expect(c.remisable, isFalse);
    });

    test('toutes les lignes prêtes -> prete, remisable', () {
      final c = mixte.avecStatutLignes(StatutCuisine.prete);
      expect(c.statut, StatutCommande.prete);
      expect(c.remisable, isTrue);
    });

    test('servie quitte l’écran cuisine', () {
      expect(mixte.avecStatutLignes(StatutCuisine.prete).servie().statut.visibleEnCuisine, isFalse);
    });
  });

  group('Postes (filtre par activité)', () {
    test('sans filtre, toutes les lignes', () {
      expect(mixte.lignesDuPoste({}), hasLength(2));
    });

    test('le poste Fast-Food ne voit que le burger', () {
      expect(mixte.lignesDuPoste({'ff'}).map((l) => l.id), ['burger']);
    });

    test('la colonne dépend des lignes du poste', () {
      final c = mixte.avecStatutLignes(StatutCuisine.prete, ['burger']);
      expect(c.etapePour({'ff'}), StatutCuisine.prete); // fini pour le grill
      expect(c.etapePour({'bar'}), StatutCuisine.enAttente); // pas commencé au bar
      expect(c.etapePour({}), StatutCuisine.enPreparation); // vue globale
    });
  });

  test('lecture du JSON de commandes_cuisine', () {
    final c = CommandeCuisineModel.depuisJson({
      'id': 'c1',
      'numero': 3,
      'type_commande': 'livraison_emporter',
      'num_table': null,
      'statut': 'en_cuisine',
      'created_at': '2026-09-27T12:00:00+00:00',
      'serveuse': 'Awa Serveuse',
      'lignes': [
        {
          'id': 'l1',
          'produit': 'Chawarma poulet',
          'activite_id': 'ff',
          'activite': 'Fast-Food',
          'quantite': 2,
          'statut': 'en_preparation',
        },
      ],
    });
    expect(c.type, TypeCommande.emporter);
    expect(c.statut, StatutCommande.enCuisine);
    expect(c.lignes.single.quantite, 2);
    expect(c.lignes.single.statut, StatutCuisine.enPreparation);
  });
}

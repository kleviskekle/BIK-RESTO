import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/features/serveuse/data/models/suggestion_models.dart';
import 'package:resto_manager/features/serveuse/domain/entities/menu_du_moment.dart';

Map<String, dynamic> _article(String id, String nom, int prix, String famille, String activite) => {
      'produit_id': id,
      'nom': nom,
      'prix': prix,
      'famille': famille,
      'activite_nom': activite,
      'image_url': null,
    };

void main() {
  group('Menus du moment (093)', () {
    test('lit genre, titre et activités', () {
      final menus = SuggestionModels.menusDepuisJson([
        {
          'plat': _article('p1', '🌯 SHAWARMA', 1500, 'plat', 'RESTAURANT'),
          'items': [_article('b1', 'AWOOYO', 850, 'boisson', 'BIERES')],
          'type': 'duo',
          'genre': 'biere',
          'mode': 'sur_place',
          'titre': 'Plat + bière',
          'prix_menu': 2350,
          'commission_cfa': 43,
        },
        {
          'plat': _article('p2', '🍔 BURGER', 1500, 'plat', 'RESTAURANT'),
          'items': [
            _article('b2', 'CHILL', 600, 'boisson', 'BIERES'),
            _article('a1', '🍟 FRITE SIMPLE', 1000, 'accompagnement', 'RESTAURANT'),
          ],
          'type': 'repas_complet',
          'genre': 'trio',
          'mode': 'emporter',
          'titre': 'Menu complet',
          'prix_menu': 3100,
          'commission_cfa': 80,
        },
      ]);
      expect(menus, hasLength(2));
      expect(menus[0].genre, GenreMenu.biere);
      expect(menus[0].mode, ModeMenu.surPlace);
      expect(menus[1].mode, ModeMenu.emporter);
      expect(menus[0].libelle, 'Plat + bière');
      expect(menus[0].commissionFcfa, 43);
      expect(menus[0].contientActivite('BIERES'), isTrue);
      expect(menus[0].contientActivite('GLACES'), isFalse);
      expect(menus[1].repasComplet, isTrue);
      expect(menus[1].contientActivite('GLACES'), isFalse);
      expect(menus[1].contientActivite('BIERES'), isTrue);
      expect(menus[1].contientActivite('RESTAURANT'), isTrue);
    });

    test('ancienne base (sans 093) : libellé d\'avant', () {
      final menus = SuggestionModels.menusDepuisJson([
        {
          'plat': {'produit_id': 'p1', 'nom': 'SPAGHETTI ROUGE', 'prix': 1500, 'famille': 'plat'},
          'items': [
            {'produit_id': 'a1', 'nom': 'ALLOCO', 'prix': 1000, 'famille': 'accompagnement'},
          ],
          'type': 'duo',
          'prix_menu': 2500,
          'commission_cfa': 50,
        },
      ]);
      expect(menus.single.genre, isNull);
      expect(menus.single.mode, isNull);
      expect(menus.single.libelle, 'Duo gagnant');
      expect(menus.single.contientActivite('RESTAURANT'), isFalse);
    });
  });
}

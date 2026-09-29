import 'package:flutter_test/flutter_test.dart';
import 'package:resto_manager/core/utils/emojis_produits.dart';

void main() {
  test('suggestions d’après les mots-clés du nom', () {
    expect(suggererEmojis('Pizza Sicilienne'), ['🍕', '🧀', '🇮🇹']);
    expect(suggererEmojis('Burger classique').first, '🍔');
    expect(suggererEmojis('Chawarma poulet').take(2), ['🌯', '🍗']);
    expect(suggererEmojis('Ailes de poulet').first, '🍗');
    expect(suggererEmojis('Alloco').first, '🍟');
    expect(suggererEmojis('Bière Flag 65 cl').first, '🍺');
    expect(suggererEmojis('Jus de bissap').first, '🧃');
    expect(suggererEmojis('Eau minérale').first, '💧');
    expect(suggererEmojis('Café noir').first, '☕');
    expect(suggererEmojis('Glace vanille').first, '🍦');
    expect(suggererEmojis('Brochette de bœuf').first, '🍢');
    expect(suggererEmojis('Poisson braisé').first, '🐟');
    expect(suggererEmojis('Cocktail maison').first, '🍹');
    expect(suggererEmojis('Article XYZ'), isEmpty);
  });

  test('repli sur la catégorie', () {
    expect(suggererEmojisProduit('Spécial maison', 'Glacier').first, '🍦');
    expect(suggererEmojisProduit('Pizza', 'Glacier').first, '🍕');
  });

  test('insertion au début ou à la fin, remplacement, retrait', () {
    expect(insererEmoji('Pizza Sicilienne', '🍕'), '🍕 Pizza Sicilienne');
    expect(insererEmoji('Pizza Sicilienne', '🍕', debut: false), 'Pizza Sicilienne 🍕');
    expect(insererEmoji('🧀 Pizza', '🍕'), '🍕 Pizza');
    expect(insererEmoji('Pizza 🍕', '🍕'), '🍕 Pizza');
    expect(emojiDuNom('🍕 Pizza'), '🍕');
    expect(emojiDuNom('Pizza 🇮🇹'), '🇮🇹');
    expect(emojiDuNom('Pizza'), isNull);
    expect(nomSansEmoji('☕ Café'), 'Café');
  });

  test('tri alphabétique sans tenir compte de l’émoji', () {
    final noms = ['🍕 Pizza', 'Alloco', '🍔 Burger']..sort((a, b) => cleTriNom(a).compareTo(cleTriNom(b)));
    expect(noms, ['Alloco', '🍔 Burger', '🍕 Pizza']);
  });
}

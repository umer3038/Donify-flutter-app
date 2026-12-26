import 'package:donify/core/enums.dart';
import 'package:donify/domain/parsing/donation_text_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = DonationTextParser();

  group('local word list', () {
    test('reads a number and a unit', () {
      final items = parser.parse('2 boxes of pasta');
      expect(items, hasLength(1));
      expect(items.single.title, 'Pasta');
      expect(items.single.category, ItemCategory.food);
      expect(items.single.quantity, 2);
      expect(items.single.unit, 'boxes');
    });

    test('reads two items from one sentence', () {
      final items = parser.parse(
        'I have 20 kg of rice and 5 gently used blankets',
      );
      expect(items, hasLength(2));
      expect(items[0].category, ItemCategory.food);
      expect(items[0].quantity, 20);
      expect(items[0].unit, 'kg');
      expect(items[1].category, ItemCategory.essentials);
      expect(items[1].quantity, 5);
      expect(items[1].condition, 'Gently used');
      expect(items[1].title, 'Blankets');
    });

    test('keeps a describing word in the title', () {
      final items = parser.parse('5 gently used winter jackets');
      expect(items.single.title, 'Winter jackets');
      expect(items.single.condition, 'Gently used');
    });

    test('reads a new item without a number', () {
      final items = parser.parse('brand new shoes');
      expect(items.single.category, ItemCategory.clothing);
      expect(items.single.quantity, 1);
      expect(items.single.unit, 'items');
      expect(items.single.condition, 'New');
    });

    test('reads number words and a dozen', () {
      expect(parser.parse('two bottles of oil').single.quantity, 2);
      final dozen = parser.parse('a dozen notebooks');
      expect(dozen.single.quantity, 12);
      expect(dozen.single.category, ItemCategory.education);
    });

    test('picks the longest phrase first', () {
      final items = parser.parse('3 first aid kits');
      expect(items.single.category, ItemCategory.medical);
      expect(items.single.title, 'First aid kits');
    });

    test('keeps hygiene and medical apart', () {
      expect(parser.parse('sanitary pads').single.category, ItemCategory.hygiene);
      expect(parser.parse('4 boxes of bandages').single.category, ItemCategory.medical);
    });

    test('puts water in food', () {
      expect(parser.parse('10 litres of water').single.category, ItemCategory.food);
    });

    test('says nothing when it knows no item', () {
      expect(parser.parse('hello there, how are you?'), isEmpty);
      expect(parser.parse('ok'), isEmpty);
    });

    test('keeps the donor text as the description', () {
      final items = parser.parse('20 kg of rice');
      expect(items.single.description, '20 kg of rice');
    });

    test('stops at five items', () {
      final items = parser.parse(
        'rice, beans, flour, sugar, salt, tea, coffee, fruit',
      );
      expect(items.length, DonationTextParser.maxItems);
    });
  });
}

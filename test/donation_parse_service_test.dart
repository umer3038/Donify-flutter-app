import 'dart:convert';

import 'package:donify/core/enums.dart';
import 'package:donify/domain/parsing/donation_parse_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('AI reader through the proxy', () {
    test('uses the local word list when no endpoint is set', () async {
      var called = false;
      final service = DonationParseService(
        endpoint: '',
        client: MockClient((_) async {
          called = true;
          return http.Response('{}', 200);
        }),
      );

      expect(service.aiEnabled, isFalse);
      final outcome = await service.parse('20 kg of rice');

      expect(called, isFalse);
      expect(outcome.source, ParseSource.local);
      expect(outcome.items.single.category, ItemCategory.food);
    });

    test('takes valid items from the proxy', () async {
      late http.Request seen;
      final service = DonationParseService(
        endpoint: 'https://proxy.test/parse',
        client: MockClient((request) async {
          seen = request;
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'title': 'Rice',
                  'category': 'food',
                  'quantity': 20,
                  'unit': 'kg',
                  'condition': 'Good',
                },
                {
                  'title': 'Blankets',
                  'category': 'essentials',
                  'quantity': 5,
                  'unit': 'items',
                  'condition': 'Gently used',
                },
              ],
            }),
            200,
          );
        }),
      );

      final outcome = await service.parse('I can give 20 kg rice and 5 blankets');

      expect(outcome.source, ParseSource.ai);
      expect(outcome.items, hasLength(2));
      expect(outcome.items.first.quantity, 20);
      expect(outcome.items.last.condition, 'Gently used');
      expect(seen.method, 'POST');
      expect(seen.headers['Content-Type'], 'application/json');
      expect(jsonDecode(seen.body)['text'], contains('blankets'));
      // The app never sends a key: the proxy holds it.
      expect(seen.url.query, isEmpty);
      expect(seen.headers.keys.join(','), isNot(contains('goog')));
    });

    test('falls back to the word list when the proxy fails', () async {
      final service = DonationParseService(
        endpoint: 'https://proxy.test/parse',
        client: MockClient((_) async => http.Response('nope', 503)),
      );

      final outcome = await service.parse('20 kg of rice');

      expect(outcome.source, ParseSource.local);
      expect(outcome.message, isNotNull);
      expect(outcome.items.single.title, 'Rice');
    });

    test('falls back when the answer is not JSON', () async {
      final service = DonationParseService(
        endpoint: 'https://proxy.test/parse',
        client: MockClient((_) async => http.Response('<html></html>', 200)),
      );

      final outcome = await service.parse('5 blankets');

      expect(outcome.source, ParseSource.local);
      expect(outcome.items.single.category, ItemCategory.essentials);
    });

    test('falls back when the AI answer has no usable item', () async {
      final service = DonationParseService(
        endpoint: 'https://proxy.test/parse',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'items': [
                {'title': 'Unknown', 'category': 'space', 'quantity': 2},
              ],
            }),
            200,
          ),
        ),
      );

      final outcome = await service.parse('5 blankets');

      expect(outcome.source, ParseSource.local);
      expect(outcome.items.single.title, 'Blankets');
    });

    test('trims the text before it leaves the device', () async {
      late String sent;
      final service = DonationParseService(
        endpoint: 'https://proxy.test/parse',
        client: MockClient((request) async {
          sent = jsonDecode(request.body)['text'] as String;
          return http.Response(jsonEncode({'items': []}), 200);
        }),
      );

      await service.parse('x' * 900);

      expect(sent.length, DonationParseService.maxTextLength);
    });
  });

  group('AI answer mapping', () {
    test('accepts category names, labels and synonyms', () {
      expect(
        DonationParseService.categoryFromAi('food'),
        ItemCategory.food,
      );
      expect(
        DonationParseService.categoryFromAi('Clothing'),
        ItemCategory.clothing,
      );
      expect(
        DonationParseService.categoryFromAi('school supplies'),
        ItemCategory.education,
      );
      expect(
        DonationParseService.categoryFromAi('health'),
        ItemCategory.medical,
      );
      expect(DonationParseService.categoryFromAi('space'), isNull);
    });

    test('keeps only the four conditions the form offers', () {
      expect(DonationParseService.conditionFromAi('brand new'), 'New');
      expect(DonationParseService.conditionFromAi('used'), 'Gently used');
      expect(DonationParseService.conditionFromAi('worn'), 'Fair');
      expect(DonationParseService.conditionFromAi('excellent'), isNull);
    });

    test('repairs a missing quantity, unit or title', () {
      final item = DonationParseService.parsedFromAiItem({
        'title': 'Rice',
        'category': 'food',
        'quantity': 0,
      });
      expect(item, isNotNull);
      expect(item!.quantity, 1);
      expect(item.unit, 'items');
      expect(DonationParseService.parsedFromAiItem({'category': 'food'}), isNull);
    });
  });
}

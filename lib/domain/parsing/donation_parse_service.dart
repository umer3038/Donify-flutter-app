import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/enums.dart';
import 'donation_text_parser.dart';

/// Where a parsed result came from.
enum ParseSource {
  /// The AI reader behind the proxy answered.
  ai,

  /// The built-in word list read the text on the device.
  local,
}

/// What the donor's sentence produced, plus where it came from.
class ParseOutcome {
  const ParseOutcome({
    required this.items,
    required this.source,
    this.message,
  });

  final List<ParsedDonation> items;
  final ParseSource source;

  /// Short, friendly reason when the AI reader was tried and did not answer.
  final String? message;

  String get sourceLabel => switch (source) {
    ParseSource.ai => 'Read by the AI reader.',
    ParseSource.local => 'Read by the built-in word list.',
  };
}

/// Reads a donation from free text.
///
/// The AI step posts the donor's sentence to a small proxy (a Cloudflare
/// Worker). The Gemini key lives in that proxy and never in the app, so the
/// device holds no secret and nothing can be copied out of it.
///
/// The app works without the proxy: when no endpoint is set, or the call
/// fails, or the answer is not usable, the local word list reads the text.
/// Parsing is only a helper. The donor checks the filled fields and posts.
class DonationParseService {
  DonationParseService({
    http.Client? client,
    String? endpoint,
    this.parser = const DonationTextParser(),
    this.timeout = const Duration(seconds: 10),
  }) : endpoint = endpoint ?? defaultEndpoint,
       _client = client ?? http.Client();

  /// Set at build time, for example
  /// `--dart-define=DONIFY_AI_URL=https://donify-parse.example.workers.dev/parse`.
  /// Empty means "local word list only".
  static const String defaultEndpoint = String.fromEnvironment(
    'DONIFY_AI_URL',
  );

  /// The proxy rejects longer text, so the app trims before sending.
  static const int maxTextLength = 600;

  final String endpoint;
  final DonationTextParser parser;
  final Duration timeout;
  final http.Client _client;

  bool get aiEnabled => endpoint.isNotEmpty;

  Future<ParseOutcome> parse(String text) async {
    final local = parser.parse(text);
    final trimmed = text.trim();
    if (!aiEnabled || trimmed.length < 3) {
      return ParseOutcome(items: local, source: ParseSource.local);
    }
    try {
      final items = await _askAi(trimmed);
      if (items.isEmpty) {
        return ParseOutcome(
          items: local,
          source: ParseSource.local,
          message: 'The AI reader found no item. The word list was used.',
        );
      }
      return ParseOutcome(items: items, source: ParseSource.ai);
    } catch (_) {
      return ParseOutcome(
        items: local,
        source: ParseSource.local,
        message: 'The AI reader did not answer. The word list was used.',
      );
    }
  }

  Future<List<ParsedDonation>> _askAi(String text) async {
    final body = jsonEncode({
      'text': text.length > maxTextLength
          ? text.substring(0, maxTextLength)
          : text,
    });
    final response = await _client
        .post(
          Uri.parse(endpoint),
          headers: const {'Content-Type': 'application/json'},
          body: body,
        )
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw http.ClientException('Proxy answered ${response.statusCode}.');
    }
    final data = jsonDecode(response.body);
    if (data is! Map) return const [];
    final rawItems = data['items'];
    if (rawItems is! List) return const [];
    final items = <ParsedDonation>[];
    for (final raw in rawItems) {
      final item = parsedFromAiItem(raw);
      if (item == null) continue;
      items.add(item);
      if (items.length >= DonationTextParser.maxItems) break;
    }
    return items;
  }

  /// Validates one item from the AI answer. Anything unexpected is dropped, so
  /// a wrong answer cannot put a broken row in the form.
  static ParsedDonation? parsedFromAiItem(Object? raw) {
    if (raw is! Map) return null;
    final category = categoryFromAi(raw['category']);
    final title = '${raw['title'] ?? ''}'.trim();
    if (category == null || title.isEmpty) return null;
    final rawQuantity = raw['quantity'];
    final quantity = rawQuantity is num
        ? rawQuantity.round().clamp(1, 100000)
        : int.tryParse('${rawQuantity ?? ''}')?.clamp(1, 100000) ?? 1;
    final unit = '${raw['unit'] ?? ''}'.trim();
    return ParsedDonation(
      title: title.length > 80 ? title.substring(0, 80) : title,
      category: category,
      quantity: quantity,
      unit: unit.isEmpty
          ? 'items'
          : (unit.length > 20 ? unit.substring(0, 20) : unit),
      condition: conditionFromAi(raw['condition']),
      description: '',
    );
  }

  /// Maps a category name, label or plain synonym to the app's categories.
  static ItemCategory? categoryFromAi(Object? raw) {
    final value = '${raw ?? ''}'.trim().toLowerCase();
    if (value.isEmpty) return null;
    for (final category in ItemCategory.values) {
      if (category.name == value || category.label.toLowerCase() == value) {
        return category;
      }
    }
    return switch (value) {
      'food & water' || 'water' || 'drinks' || 'groceries' => ItemCategory.food,
      'clothes' || 'apparel' => ItemCategory.clothing,
      'supplies' || 'household' || 'shelter' => ItemCategory.essentials,
      'school' || 'school supplies' => ItemCategory.education,
      'sanitation' || 'personal care' => ItemCategory.hygiene,
      'health' || 'first aid' || 'medication' => ItemCategory.medical,
      _ => null,
    };
  }

  /// Only the four conditions the form offers are accepted.
  static String? conditionFromAi(Object? raw) {
    final value = '${raw ?? ''}'.trim().toLowerCase();
    return switch (value) {
      'new' || 'brand new' => 'New',
      'good' => 'Good',
      'gently used' || 'used' || 'second hand' || 'second-hand' =>
        'Gently used',
      'fair' || 'worn' => 'Fair',
      _ => null,
    };
  }
}

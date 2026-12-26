import '../../core/enums.dart';

/// One item found in the donor's own words.
class ParsedDonation {
  const ParsedDonation({
    required this.title,
    required this.category,
    required this.quantity,
    required this.unit,
    this.condition,
    this.description = '',
  });

  final String title;
  final ItemCategory category;
  final int quantity;
  final String unit;

  /// Null when the text did not say how good the items are, so the form keeps
  /// the donor's own choice.
  final String? condition;

  /// The donor's original words, used as the first draft of the description.
  final String description;

  @override
  String toString() =>
      'ParsedDonation($title, ${category.name}, $quantity $unit)';
}

/// Reads a donation from plain words without any network.
///
/// This is the fallback for the AI reader and the only reader when the app is
/// built without an AI endpoint. It uses a fixed word list, so it understands
/// common goods and simple numbers ("2 boxes of pasta", "a dozen notebooks")
/// and nothing else. It never guesses a category: text with no known item
/// returns an empty list and the donor fills the form by hand.
class DonationTextParser {
  const DonationTextParser();

  /// The most items one sentence may produce.
  static const int maxItems = 5;

  static final RegExp _separator = RegExp(
    r'[;,\n]|&|\+|\band\b|\bplus\b|\balso\b|\bwith\b',
  );

  static final RegExp _numberWithUnit = RegExp(
    r'(\d{1,6})\s*(kg|kilo|kilos|kilogram|kilograms|g|gram|grams|litre|litres|'
    r'liter|liters|l|ml|box|boxes|bag|bags|pack|packs|packet|packets|bottle|'
    r'bottles|can|cans|tin|tins|carton|cartons|sack|sacks|piece|pieces|pair|'
    r'pairs|set|sets|item|items|unit|units|dozen)\b',
  );

  static final RegExp _digits = RegExp(r'\d{1,6}');
  static final RegExp _words = RegExp(r'[^a-z0-9]+');

  static const Map<String, int> _numberWords = {
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
    'eleven': 11,
    'twelve': 12,
    'fifteen': 15,
    'twenty': 20,
    'thirty': 30,
    'forty': 40,
    'fifty': 50,
    'hundred': 100,
  };

  static const Map<String, String> _units = {
    'kg': 'kg',
    'kilo': 'kg',
    'kilos': 'kg',
    'kilogram': 'kg',
    'kilograms': 'kg',
    'g': 'g',
    'gram': 'g',
    'grams': 'g',
    'litre': 'litres',
    'litres': 'litres',
    'liter': 'litres',
    'liters': 'litres',
    'l': 'litres',
    'ml': 'ml',
    'box': 'boxes',
    'boxes': 'boxes',
    'bag': 'bags',
    'bags': 'bags',
    'pack': 'packs',
    'packs': 'packs',
    'packet': 'packs',
    'packets': 'packs',
    'bottle': 'bottles',
    'bottles': 'bottles',
    'can': 'cans',
    'cans': 'cans',
    'tin': 'tins',
    'tins': 'tins',
    'carton': 'cartons',
    'cartons': 'cartons',
    'sack': 'sacks',
    'sacks': 'sacks',
    'piece': 'pieces',
    'pieces': 'pieces',
    'pair': 'pairs',
    'pairs': 'pairs',
    'set': 'sets',
    'sets': 'sets',
    'item': 'items',
    'items': 'items',
    'unit': 'units',
    'units': 'units',
    'dozen': 'dozen',
  };

  /// Words that describe the gift but do not belong in its title.
  static const Set<String> _skipWords = {
    'a',
    'an',
    'about',
    'also',
    'and',
    'any',
    'are',
    'brand',
    'couple',
    'donate',
    'donating',
    'extra',
    'fair',
    'faded',
    'few',
    'for',
    'from',
    'gently',
    'give',
    'got',
    'hand',
    'has',
    'have',
    'i',
    'in',
    'just',
    'lightly',
    'my',
    'never',
    'new',
    'of',
    'old',
    'only',
    'owned',
    'pre',
    'rough',
    'second',
    'sealed',
    'several',
    'some',
    'spare',
    'the',
    'to',
    'unused',
    'used',
    'with',
    'worn',
  };

  /// Singular item stems with the category they belong to. Plurals are matched
  /// by adding "s" or "es" to the stem.
  static const List<_ItemWord> _items = [
    // Food and water.
    _ItemWord('rice', ItemCategory.food),
    _ItemWord('bean', ItemCategory.food),
    _ItemWord('bread', ItemCategory.food),
    _ItemWord('milk', ItemCategory.food),
    _ItemWord('water', ItemCategory.food),
    _ItemWord('food', ItemCategory.food),
    _ItemWord('meal', ItemCategory.food),
    _ItemWord('pasta', ItemCategory.food),
    _ItemWord('flour', ItemCategory.food),
    _ItemWord('sugar', ItemCategory.food),
    _ItemWord('cooking oil', ItemCategory.food),
    _ItemWord('oil', ItemCategory.food),
    _ItemWord('fruit', ItemCategory.food),
    _ItemWord('vegetable', ItemCategory.food),
    _ItemWord('meat', ItemCategory.food),
    _ItemWord('chicken', ItemCategory.food),
    _ItemWord('fish', ItemCategory.food),
    _ItemWord('canned food', ItemCategory.food),
    _ItemWord('cereal', ItemCategory.food),
    _ItemWord('egg', ItemCategory.food),
    _ItemWord('baby food', ItemCategory.food),
    _ItemWord('snack', ItemCategory.food),
    _ItemWord('noodle', ItemCategory.food),
    _ItemWord('juice', ItemCategory.food),
    _ItemWord('salt', ItemCategory.food),
    _ItemWord('maize', ItemCategory.food),
    _ItemWord('cooking fat', ItemCategory.food),
    _ItemWord('lentil', ItemCategory.food),
    _ItemWord('soup', ItemCategory.food),
    _ItemWord('tea', ItemCategory.food),
    _ItemWord('coffee', ItemCategory.food),
    _ItemWord('yoghurt', ItemCategory.food),
    _ItemWord('butter', ItemCategory.food),
    _ItemWord('cheese', ItemCategory.food),
    _ItemWord('banana', ItemCategory.food),
    _ItemWord('orange', ItemCategory.food),
    _ItemWord('apple', ItemCategory.food),
    _ItemWord('cabbage', ItemCategory.food),
    _ItemWord('onion', ItemCategory.food),
    _ItemWord('potato', ItemCategory.food),
    _ItemWord('tomato', ItemCategory.food),
    // Clothing.
    _ItemWord('clothes', ItemCategory.clothing),
    _ItemWord('clothing', ItemCategory.clothing),
    _ItemWord('shirt', ItemCategory.clothing),
    _ItemWord('t-shirt', ItemCategory.clothing),
    _ItemWord('trouser', ItemCategory.clothing),
    _ItemWord('jean', ItemCategory.clothing),
    _ItemWord('dress', ItemCategory.clothing),
    _ItemWord('jacket', ItemCategory.clothing),
    _ItemWord('coat', ItemCategory.clothing),
    _ItemWord('sweater', ItemCategory.clothing),
    _ItemWord('jumper', ItemCategory.clothing),
    _ItemWord('shoe', ItemCategory.clothing),
    _ItemWord('sneaker', ItemCategory.clothing),
    _ItemWord('sock', ItemCategory.clothing),
    _ItemWord('scarf', ItemCategory.clothing),
    _ItemWord('hat', ItemCategory.clothing),
    _ItemWord('underwear', ItemCategory.clothing),
    _ItemWord('uniform', ItemCategory.clothing),
    _ItemWord('sandal', ItemCategory.clothing),
    _ItemWord('boot', ItemCategory.clothing),
    _ItemWord('tracksuit', ItemCategory.clothing),
    // Essentials.
    _ItemWord('blanket', ItemCategory.essentials),
    _ItemWord('mattress', ItemCategory.essentials),
    _ItemWord('pot', ItemCategory.essentials),
    _ItemWord('pan', ItemCategory.essentials),
    _ItemWord('kitchen set', ItemCategory.essentials),
    _ItemWord('candle', ItemCategory.essentials),
    _ItemWord('matchbox', ItemCategory.essentials),
    _ItemWord('matches', ItemCategory.essentials),
    _ItemWord('torch', ItemCategory.essentials),
    _ItemWord('flashlight', ItemCategory.essentials),
    _ItemWord('bucket', ItemCategory.essentials),
    _ItemWord('jerrycan', ItemCategory.essentials),
    _ItemWord('jerry can', ItemCategory.essentials),
    _ItemWord('sleeping bag', ItemCategory.essentials),
    _ItemWord('tent', ItemCategory.essentials),
    _ItemWord('rope', ItemCategory.essentials),
    _ItemWord('battery', ItemCategory.essentials),
    _ItemWord('mat', ItemCategory.essentials),
    _ItemWord('bedding', ItemCategory.essentials),
    _ItemWord('sheet', ItemCategory.essentials),
    _ItemWord('pillow', ItemCategory.essentials),
    _ItemWord('basin', ItemCategory.essentials),
    _ItemWord('cutlery', ItemCategory.essentials),
    _ItemWord('plate', ItemCategory.essentials),
    _ItemWord('cup', ItemCategory.essentials),
    _ItemWord('tool', ItemCategory.essentials),
    // Education.
    _ItemWord('book', ItemCategory.education),
    _ItemWord('notebook', ItemCategory.education),
    _ItemWord('pencil', ItemCategory.education),
    _ItemWord('pen', ItemCategory.education),
    _ItemWord('school bag', ItemCategory.education),
    _ItemWord('backpack', ItemCategory.education),
    _ItemWord('crayon', ItemCategory.education),
    _ItemWord('textbook', ItemCategory.education),
    _ItemWord('stationery', ItemCategory.education),
    _ItemWord('exercise book', ItemCategory.education),
    _ItemWord('school uniform', ItemCategory.education),
    _ItemWord('reader', ItemCategory.education),
    _ItemWord('chalk', ItemCategory.education),
    _ItemWord('calculator', ItemCategory.education),
    // Hygiene.
    _ItemWord('soap', ItemCategory.hygiene),
    _ItemWord('shampoo', ItemCategory.hygiene),
    _ItemWord('toothpaste', ItemCategory.hygiene),
    _ItemWord('toothbrush', ItemCategory.hygiene),
    _ItemWord('sanitary pad', ItemCategory.hygiene),
    _ItemWord('pad', ItemCategory.hygiene),
    _ItemWord('diaper', ItemCategory.hygiene),
    _ItemWord('nappy', ItemCategory.hygiene),
    _ItemWord('detergent', ItemCategory.hygiene),
    _ItemWord('washing powder', ItemCategory.hygiene),
    _ItemWord('toilet paper', ItemCategory.hygiene),
    _ItemWord('tissue', ItemCategory.hygiene),
    _ItemWord('hand sanitizer', ItemCategory.hygiene),
    _ItemWord('sanitiser', ItemCategory.hygiene),
    _ItemWord('sanitizer', ItemCategory.hygiene),
    _ItemWord('disinfectant', ItemCategory.hygiene),
    _ItemWord('razor', ItemCategory.hygiene),
    _ItemWord('comb', ItemCategory.hygiene),
    _ItemWord('towel', ItemCategory.hygiene),
    // Medical.
    _ItemWord('medicine', ItemCategory.medical),
    _ItemWord('bandage', ItemCategory.medical),
    _ItemWord('plaster', ItemCategory.medical),
    _ItemWord('first aid kit', ItemCategory.medical),
    _ItemWord('first aid', ItemCategory.medical),
    _ItemWord('painkiller', ItemCategory.medical),
    _ItemWord('paracetamol', ItemCategory.medical),
    _ItemWord('antibiotic', ItemCategory.medical),
    _ItemWord('thermometer', ItemCategory.medical),
    _ItemWord('face mask', ItemCategory.medical),
    _ItemWord('mask', ItemCategory.medical),
    _ItemWord('glove', ItemCategory.medical),
    _ItemWord('syringe', ItemCategory.medical),
    _ItemWord('insulin', ItemCategory.medical),
    _ItemWord('vitamin', ItemCategory.medical),
    _ItemWord('antiseptic', ItemCategory.medical),
    _ItemWord('crutch', ItemCategory.medical),
    _ItemWord('wheelchair', ItemCategory.medical),
  ];

  /// Longest phrases first, so "first aid kit" wins over "first aid".
  static final List<_ItemWord> _itemsByLength = [..._items]
    ..sort((a, b) => b.word.length.compareTo(a.word.length));

  /// Returns up to [maxItems] items, each with a guessed category, quantity,
  /// unit and title. The donor confirms the result before it fills the form.
  List<ParsedDonation> parse(String raw) {
    final original = raw.trim();
    if (original.length < 3) return const [];
    final items = <ParsedDonation>[];
    for (final piece in original.toLowerCase().split(_separator)) {
      final segment = _clean(piece);
      if (segment.isEmpty) continue;
      final item = _parseSegment(segment, original);
      if (item == null) continue;
      final duplicate = items.any(
        (other) =>
            other.category == item.category &&
            other.title.toLowerCase() == item.title.toLowerCase(),
      );
      if (duplicate) continue;
      items.add(item);
      if (items.length >= maxItems) break;
    }
    return items;
  }

  static String _clean(String text) => text
      .replaceAll(RegExp(r"[^a-z0-9\s\-']"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  ParsedDonation? _parseSegment(String segment, String original) {
    final found = _findItem(segment);
    if (found == null) return null;
    return ParsedDonation(
      title: _titleOf(segment, found),
      category: found.entry.category,
      quantity: _quantityOf(segment),
      unit: _unitOf(segment) ?? 'items',
      condition: _conditionOf(segment),
      description: original.length > 300
          ? original.substring(0, 300)
          : original,
    );
  }

  /// Returns the word list entry and the word as the donor wrote it, so the
  /// title keeps the donor's plural ("Blankets", not "Blanket").
  static _FoundItem? _findItem(String segment) {
    final padded = ' $segment ';
    for (final entry in _itemsByLength) {
      for (final suffix in const ['', 's', 'es']) {
        final word = '${entry.word}$suffix';
        if (padded.contains(' $word ')) return _FoundItem(entry, word);
      }
    }
    return null;
  }

  static int _quantityOf(String segment) {
    final withUnit = _numberWithUnit.firstMatch(segment);
    if (withUnit != null) {
      final value = int.tryParse(withUnit.group(1)!) ?? 1;
      return value.clamp(1, 100000);
    }
    final digits = _digits.firstMatch(segment);
    if (digits != null) {
      final value = int.tryParse(digits.group(0)!) ?? 0;
      if (value > 0) return value.clamp(1, 100000);
    }
    final words = segment.split(' ');
    for (var i = 0; i < words.length; i++) {
      final word = words[i].replaceAll(RegExp(r'[^a-z]'), '');
      if (word == 'a' && i + 1 < words.length) {
        final next = words[i + 1].replaceAll(RegExp(r'[^a-z]'), '');
        if (next == 'dozen') return 12;
        if (next == 'couple') return 2;
        if (next == 'few' || next == 'several') return 3;
      }
      final value = _numberWords[word];
      if (value != null) return value;
    }
    return 1;
  }

  static String? _unitOf(String segment) {
    final withUnit = _numberWithUnit.firstMatch(segment);
    if (withUnit == null) return null;
    return _units[withUnit.group(2)!] ?? withUnit.group(2)!;
  }

  static String? _conditionOf(String segment) {
    if (RegExp(
      r"\b(brand new|new|unused|sealed|never used)\b",
    ).hasMatch(segment)) {
      return 'New';
    }
    if (RegExp(
      r"\b(gently used|lightly used|used|second-?hand|pre-?owned)\b",
    ).hasMatch(segment)) {
      return 'Gently used';
    }
    if (RegExp(r'\b(old|worn|fair|faded|rough)\b').hasMatch(segment)) {
      return 'Fair';
    }
    return null;
  }

  static String _titleOf(String segment, _FoundItem found) {
    final start = segment.indexOf(found.word);
    final before = start > 0 ? segment.substring(0, start) : '';
    final descriptors = before
        .split(_words)
        .where(
          (word) =>
              word.isNotEmpty &&
              !_skipWords.contains(word) &&
              !_units.containsKey(word) &&
              !_numberWords.containsKey(word) &&
              int.tryParse(word) == null,
        )
        .toList();
    final tail = descriptors.length > 2
        ? descriptors.sublist(descriptors.length - 2)
        : descriptors;
    final phrase = [...tail, found.word].join(' ');
    return _capitalise(phrase);
  }

  static String _capitalise(String value) {
    if (value.isEmpty) return value;
    return '${value[0].toUpperCase()}${value.substring(1)}';
  }
}

class _ItemWord {
  const _ItemWord(this.word, this.category);
  final String word;
  final ItemCategory category;
}

class _FoundItem {
  const _FoundItem(this.entry, this.word);
  final _ItemWord entry;
  final String word;
}

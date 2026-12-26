/// Tunable weights for the donation ↔ NGO request match score.
///
/// Each weight is a share of the final 0..1 score. The five values are
/// normalised before use, so a half-finished edit on the admin screen can never
/// change the scale of the score. The defaults match the agreed design:
/// distance 30, category 25, quantity 20, urgency 15, reliability 10.
class MatchWeights {
  const MatchWeights({
    this.distance = 0.30,
    this.category = 0.25,
    this.quantity = 0.20,
    this.urgency = 0.15,
    this.reliability = 0.10,
  });

  final double distance;
  final double category;
  final double quantity;
  final double urgency;
  final double reliability;

  static const MatchWeights defaults = MatchWeights();

  /// Identifier of the single configuration row, so every device edits the
  /// same document.
  static const String configId = 'matching';

  /// Slider labels and the matching column names.
  static const List<String> factorKeys = [
    'distance',
    'category',
    'quantity',
    'urgency',
    'reliability',
  ];

  static const List<String> factorLabels = [
    'Distance',
    'Category match',
    'Quantity fit',
    'Urgency and deadline',
    'NGO reliability',
  ];

  double get total => distance + category + quantity + urgency + reliability;

  bool get isZero => total <= 0;

  bool get isBalanced => (total - 1).abs() < 0.001;

  List<double> get values => [distance, category, quantity, urgency, reliability];

  /// Weights that sum to 1. A zeroed config falls back to the defaults.
  MatchWeights normalised() {
    if (isZero) return defaults;
    if (isBalanced) return this;
    return MatchWeights(
      distance: distance / total,
      category: category / total,
      quantity: quantity / total,
      urgency: urgency / total,
      reliability: reliability / total,
    );
  }

  MatchWeights copyWith({
    double? distance,
    double? category,
    double? quantity,
    double? urgency,
    double? reliability,
  }) => MatchWeights(
    distance: distance ?? this.distance,
    category: category ?? this.category,
    quantity: quantity ?? this.quantity,
    urgency: urgency ?? this.urgency,
    reliability: reliability ?? this.reliability,
  );

  /// The weight for one named factor, used by the admin sliders.
  double valueOf(String key) => switch (key) {
    'distance' => distance,
    'category' => category,
    'quantity' => quantity,
    'urgency' => urgency,
    'reliability' => reliability,
    _ => 0,
  };

  /// Returns a copy with one named factor changed.
  MatchWeights withFactor(String key, double value) => switch (key) {
    'distance' => copyWith(distance: value),
    'category' => copyWith(category: value),
    'quantity' => copyWith(quantity: value),
    'urgency' => copyWith(urgency: value),
    'reliability' => copyWith(reliability: value),
    _ => this,
  };

  /// Reads a stored row. Missing or broken values fall back to the defaults,
  /// so an old document cannot break matching.
  factory MatchWeights.fromMap(Map<String, Object?> map) {
    double read(String key, double fallback) {
      final raw = map[key];
      final value = raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}');
      if (value == null || value.isNaN || value.isInfinite) return fallback;
      return value.clamp(0.0, 1.0).toDouble();
    }

    final weights = MatchWeights(
      distance: read('distance', defaults.distance),
      category: read('category', defaults.category),
      quantity: read('quantity', defaults.quantity),
      urgency: read('urgency', defaults.urgency),
      reliability: read('reliability', defaults.reliability),
    );
    return weights.normalised();
  }

  Map<String, Object?> toMap() => {
    'id': configId,
    'distance': distance,
    'category': category,
    'quantity': quantity,
    'urgency': urgency,
    'reliability': reliability,
  };

  @override
  bool operator ==(Object other) =>
      other is MatchWeights &&
      other.distance == distance &&
      other.category == category &&
      other.quantity == quantity &&
      other.urgency == urgency &&
      other.reliability == reliability;

  @override
  int get hashCode =>
      Object.hash(distance, category, quantity, urgency, reliability);

  @override
  String toString() =>
      'MatchWeights(distance: $distance, category: $category, '
      'quantity: $quantity, urgency: $urgency, reliability: $reliability)';
}

/// Last weights loaded from the database.
///
/// Screens that score matches while they build (the donation composer) read
/// this, so a preview uses the same weights as the saved match row without
/// making every widget asynchronous. [MatchingService.rank] takes an explicit
/// argument when a caller needs different weights.
class MatchWeightsCache {
  MatchWeightsCache._();

  static MatchWeights _current = MatchWeights.defaults;

  static MatchWeights get current => _current;

  static void set(MatchWeights weights) {
    _current = weights.normalised();
  }

  static void reset() {
    _current = MatchWeights.defaults;
  }
}

import 'package:donify/domain/matching/match_weights.dart';
import 'package:donify/domain/models/match.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('defaults add up to 100 percent', () {
    const weights = MatchWeights.defaults;
    expect(weights.total, closeTo(1, 1e-9));
    expect(weights.distance, 0.30);
    expect(weights.category, 0.25);
    expect(weights.quantity, 0.20);
    expect(weights.urgency, 0.15);
    expect(weights.reliability, 0.10);
    expect(weights.isBalanced, isTrue);
  });

  test('an unbalanced config is scaled to 100 percent', () {
    const weights = MatchWeights(
      distance: 0.6,
      category: 0.6,
      quantity: 0.2,
      urgency: 0.2,
      reliability: 0.4,
    );
    final scaled = weights.normalised();
    expect(scaled.total, closeTo(1, 1e-9));
    expect(scaled.distance, closeTo(0.3, 1e-9));
    expect(scaled.category, closeTo(0.3, 1e-9));
    expect(scaled.reliability, closeTo(0.2, 1e-9));
  });

  test('an all-zero config falls back to the defaults', () {
    const zero = MatchWeights(
      distance: 0,
      category: 0,
      quantity: 0,
      urgency: 0,
      reliability: 0,
    );
    expect(zero.normalised(), MatchWeights.defaults);
    expect(zero.isZero, isTrue);
  });

  test('fromMap clamps, repairs and reads a stored row', () {
    final weights = MatchWeights.fromMap({
      'distance': 2.0, // out of range
      'category': '0.25',
      'quantity': 'broken',
      'urgency': 0.5,
      // reliability missing
    });
    // Raw values: 1.0, 0.25, 0.20, 0.5, 0.10 (total 2.05), then scaled.
    expect(weights.distance, closeTo(1 / 2.05, 1e-9));
    expect(weights.category, closeTo(0.25 / 2.05, 1e-9));
    expect(weights.quantity, closeTo(0.20 / 2.05, 1e-9));
    expect(weights.urgency, closeTo(0.5 / 2.05, 1e-9));
    expect(weights.reliability, closeTo(0.10 / 2.05, 1e-9));
    expect(weights.total, closeTo(1, 1e-9));
  });

  test('toMap round-trips through fromMap', () {
    const weights = MatchWeights(
      distance: 0.4,
      category: 0.2,
      quantity: 0.2,
      urgency: 0.1,
      reliability: 0.1,
    );
    final restored = MatchWeights.fromMap(weights.toMap());
    expect(restored, weights);
    expect(weights.toMap()['id'], MatchWeights.configId);
  });

  test('withFactor changes one value and keeps the rest', () {
    final updated = MatchWeights.defaults.withFactor('quantity', 0.35);
    expect(updated.quantity, 0.35);
    expect(updated.distance, MatchWeights.defaults.distance);
    expect(updated.valueOf('quantity'), 0.35);
    expect(MatchWeights.defaults.withFactor('unknown', 0.4),
        MatchWeights.defaults);
  });

  test('the cache follows the last saved config and can reset', () {
    MatchWeightsCache.set(
      const MatchWeights(
        distance: 1,
        category: 0,
        quantity: 0,
        urgency: 0,
        reliability: 0,
      ),
    );
    expect(MatchWeightsCache.current.distance, 1);
    MatchWeightsCache.reset();
    expect(MatchWeightsCache.current, MatchWeights.defaults);
  });

  test('factor breakdown survives a JSON round trip', () {
    const factors = MatchFactors(
      distance: 0.8,
      category: 1,
      quantity: 0.5,
      urgency: 0.645,
      reliability: 0.6,
    );
    final restored = MatchFactors.fromJson(factors.toJson());
    expect(restored, factors);
    expect(MatchFactors.fromJson(null), MatchFactors.empty);
    expect(MatchFactors.fromJson('not json'), MatchFactors.empty);
  });
}

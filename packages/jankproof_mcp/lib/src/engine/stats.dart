import 'dart:math' as math;

/// The [p]th percentile (0 to 100) of [values], with linear interpolation
/// between the two nearest ranks. Returns NaN for an empty list.
///
/// Throws an [ArgumentError] when [p] is outside 0 to 100 (or NaN).
///
/// Same formula as the Phase 0 spike, so engine numbers match the measured
/// results in `docs/SPIKE_RESULTS.md`.
double percentile(List<double> values, double p) {
  if (p.isNaN || p < 0 || p > 100) {
    throw ArgumentError.value(p, 'p', 'must be between 0 and 100');
  }
  if (values.isEmpty) return double.nan;
  final s = List<double>.of(values)..sort();
  final rank = p / 100 * (s.length - 1);
  final lo = rank.floor(), hi = rank.ceil();
  return s[lo] + (s[hi] - s[lo]) * (rank - lo);
}

/// The middle value of [values]. NaN for an empty list.
double median(List<double> values) => percentile(values, 50);

/// Median absolute deviation: a spread measure that one wild value can't
/// drag around (unlike the standard deviation).
double medianAbsoluteDeviation(List<double> values) {
  if (values.isEmpty) return double.nan;
  final m = median(values);
  return median([for (final v in values) (v - m).abs()]);
}

/// How much a set of values varies.
class Spread {
  /// A spread with every field given.
  const Spread({
    required this.median,
    required this.min,
    required this.max,
    required this.mean,
    required this.cvPct,
  });

  /// Summary of [values]. All fields are NaN for an empty list.
  factory Spread.of(List<double> values) {
    if (values.isEmpty) {
      return const Spread(
        median: double.nan,
        min: double.nan,
        max: double.nan,
        mean: double.nan,
        cvPct: double.nan,
      );
    }
    final mean = values.reduce((a, b) => a + b) / values.length;
    final variance =
        values.map((x) => (x - mean) * (x - mean)).reduce((a, b) => a + b) /
        values.length;
    return Spread(
      median: percentile(values, 50),
      min: values.reduce(math.min),
      max: values.reduce(math.max),
      mean: mean,
      cvPct: mean == 0 ? 0 : math.sqrt(variance) * 100 / mean,
    );
  }

  /// The middle value.
  final double median;

  /// The smallest value.
  final double min;

  /// The largest value.
  final double max;

  /// The average.
  final double mean;

  /// Coefficient of variation: standard deviation as a percentage of the mean.
  final double cvPct;
}

/// Two-sided sign test: the chance of a split at least this lopsided
/// between [positives] and [negatives] if the change were really zero
/// (each pair a coin flip). Ties are left out by the caller.
///
/// 10 of 10 pairs agreeing gives about 0.002; 6 of 6 gives about 0.03;
/// 5 of 5 gives 0.0625, which is why a verdict needs at least 6 pairs.
double signTestPValue(int positives, int negatives) {
  final n = positives + negatives;
  if (n == 0) return 1;
  final k = math.min(positives, negatives);
  // Sum of C(n, i) / 2^n for i <= k, computed in floating point.
  var term = math.pow(0.5, n).toDouble(); // C(n, 0) / 2^n
  var tail = term;
  for (var i = 1; i <= k; i++) {
    term = term * (n - i + 1) / i;
    tail += term;
  }
  return math.min(1.0, 2 * tail);
}

/// Percentage change from [before] to [after]. Negative means smaller
/// (for frame times: faster).
double percentChange(double before, double after) =>
    before == 0 ? double.nan : (after - before) / before * 100;

/// Decides when warm-up replays can stop.
///
/// The spike found that early runs are outliers (code not yet compiled hot,
/// caches empty): in 2 of 4 batches the first measured runs had fewer
/// frames and higher tail times. So instead of a fixed number of warm-ups,
/// keep going until the last two runs agree.
class WarmupPolicy {
  /// A policy. [minRuns] must be at least 2 (the check compares the last
  /// two runs) and [maxRuns] at least [minRuns].
  const WarmupPolicy({this.minRuns = 2, this.maxRuns = 6, this.agreePct = 3})
    : assert(minRuns >= 2, 'minRuns must be at least 2'),
      assert(maxRuns >= minRuns, 'maxRuns must be at least minRuns');

  /// Always do at least this many warm-up runs (2 or more).
  final int minRuns;

  /// Stop after this many even if runs never agree (and say so).
  final int maxRuns;

  /// The last two runs agree when they differ by at most this percentage.
  final double agreePct;

  /// [history] holds one value per warm-up run so far, oldest first,
  /// usually the headline metric (p90 of the slower thread).
  ///
  /// Throws an [ArgumentError] when [minRuns] is below 2 (asserts catch
  /// this in debug builds; this catches it in release builds too).
  WarmupState check(List<double> history) {
    if (minRuns < 2) {
      throw ArgumentError.value(
        minRuns,
        'minRuns',
        'must be at least 2: warm-up compares the last two runs',
      );
    }
    final n = history.length;
    if (n < minRuns) return WarmupState.notYet;
    final a = history[n - 2], b = history[n - 1];
    final base = (a.abs() + b.abs()) / 2;
    final diffPct = base == 0 ? 0 : (a - b).abs() / base * 100;
    if (diffPct <= agreePct) return WarmupState.settled;
    if (n >= maxRuns) return WarmupState.gaveUp;
    return WarmupState.notYet;
  }
}

/// What [WarmupPolicy.check] decided.
enum WarmupState {
  /// Do another warm-up run.
  notYet,

  /// The last two runs agree: start measuring.
  settled,

  /// Hit the limit without two runs agreeing. Measure anyway, but tell the
  /// user the app or machine is unsteady.
  gaveUp;

  /// True when warm-up can stop ([settled] or [gaveUp]).
  bool get done => this != notYet;
}

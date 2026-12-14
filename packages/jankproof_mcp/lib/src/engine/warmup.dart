/// Decides when warm-up replays can stop.
///
/// The spike found that early runs are outliers (code not yet compiled hot,
/// caches empty): in 2 of 4 batches the first measured runs had fewer
/// frames and higher tail times. So instead of a fixed number of warm-ups,
/// keep going until the last two runs agree.
class WarmupPolicy {
  const WarmupPolicy({this.minRuns = 2, this.maxRuns = 6, this.agreePct = 3});

  /// Always do at least this many warm-up runs.
  final int minRuns;

  /// Stop after this many even if runs never agree (and say so).
  final int maxRuns;

  /// The last two runs agree when they differ by at most this percentage.
  final double agreePct;

  /// [history] holds one value per warm-up run so far, oldest first,
  /// usually the headline metric (p90 of the slower thread).
  WarmupState check(List<double> history) {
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

enum WarmupState {
  /// Do another warm-up run.
  notYet,

  /// The last two runs agree: start measuring.
  settled,

  /// Hit the limit without two runs agreeing. Measure anyway, but tell the
  /// user the app or machine is unsteady.
  gaveUp;

  bool get done => this != notYet;
}

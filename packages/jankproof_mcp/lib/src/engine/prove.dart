import 'frames.dart';
import 'replay_check.dart';
import 'stats.dart';

/// Before/after values compared pair by pair.
///
/// Each "after" run is compared with the "before" run just before it
/// (A B A B ...), so if the machine slows down halfway both sides of a pair
/// slow down together. In the spike this gave −9.6% for a true −10% change
/// under CPU load, where comparing group medians gave an unclear −7.9%.
class PairedComparison {
  PairedComparison._(this.changesPct, this.beforeMedian, this.afterMedian)
    : medianChangePct = median(changesPct),
      faster = changesPct.where((c) => c < 0).length,
      slower = changesPct.where((c) => c > 0).length {
    pValue = signTestPValue(slower, faster);
    final mad = medianAbsoluteDeviation(changesPct);
    // 1.4826 * MAD estimates the standard deviation for normal data. The
    // floor stops perfectly steady runs from flagging tiny wobbles.
    final limit = [
      3 * 1.4826 * mad,
      _minOutlierGapPts,
    ].reduce((a, b) => a > b ? a : b);
    outlierPairs = [
      for (var i = 0; i < changesPct.length; i++)
        if ((changesPct[i] - medianChangePct).abs() > limit) i,
    ];
  }

  /// Compares [before] and [after], one value per pair in run order.
  /// Pairs whose change can't be computed (a zero "before") are left out.
  factory PairedComparison.of(List<double> before, List<double> after) {
    if (before.length != after.length) {
      throw ArgumentError('before and after must have one value per pair');
    }
    return PairedComparison._(
      [
        for (var i = 0; i < before.length; i++)
          percentChange(before[i], after[i]),
      ].where((c) => !c.isNaN).toList(),
      median(before),
      median(after),
    );
  }

  static const double _minOutlierGapPts = 3;

  /// Change of each pair in percent. Negative is faster.
  final List<double> changesPct;

  /// The typical change in percent. Negative is faster.
  final double medianChangePct;

  /// Median of the "before" values.
  final double beforeMedian;

  /// Median of the "after" values.
  final double afterMedian;

  /// Pairs where "after" was faster.
  final int faster;

  /// Pairs where "after" was slower.
  final int slower;

  /// Sign-test p-value: how likely a split this lopsided is by chance.
  late final double pValue;

  /// Pairs whose change is far from the rest, usually because the machine
  /// got busy in the middle of that pair. Reported, not removed: the median
  /// already ignores them.
  late final List<int> outlierPairs;

  /// Pairs compared.
  int get pairs => changesPct.length;
}

/// When a before/after difference counts as a verdict.
class ProvePolicy {
  /// A policy; the defaults are the ones the tab and MCP server use.
  const ProvePolicy({
    this.minPairs = 6,
    this.minEffectPct = 3,
    this.maxPValue = 0.05,
    this.frameCountNotePct = 15,
    this.replayCheck = const ReplayCheckPolicy(),
  });

  /// Fewer than 6 pairs can't reach p < 0.05 with a sign test even if all
  /// agree. 10 pairs is the default the tab asks for.
  final int minPairs;

  /// Smaller changes are treated as no change, even when consistent: users
  /// can't feel them and they're within build-to-build noise.
  final double minEffectPct;

  /// A change counts only when the sign test's p-value is below this.
  final double maxPValue;

  /// Mention runs whose frame count is this far from the typical run.
  final double frameCountNotePct;

  /// How strict the replay check is.
  final ReplayCheckPolicy replayCheck;
}

/// The kind of answer a Prove gives.
enum ProveStatus {
  /// "After" is clearly faster.
  improved,

  /// "After" is clearly slower.
  regressed,

  /// No change bigger than run-to-run noise.
  noClearChange,

  /// The replays didn't match, or too few pairs were usable: no verdict.
  cannotCompare,
}

/// The answer for one scenario or screen.
class ProveResult {
  /// A result; normally made by [prove].
  const ProveResult({
    required this.status,
    required this.headline,
    required this.comparisons,
    required this.issues,
    required this.notes,
    required this.pairsUsed,
    required this.pairsDropped,
    required this.verdict,
    required this.evidence,
  });

  /// The kind of answer.
  final ProveStatus status;

  /// The metric the verdict is about: the p90 of the thread (UI or raster)
  /// that clearly changed, the bigger change if both did. With no clear
  /// change, the thread that was slower before.
  final Metric headline;

  /// Every metric, compared on the pairs that passed the replay check.
  /// Empty when [status] is [ProveStatus.cannotCompare].
  final Map<Metric, PairedComparison> comparisons;

  /// What the replay check found, if anything.
  final List<ReplayIssue> issues;

  /// Things worth knowing that don't change the verdict.
  final List<String> notes;

  /// Pairs the verdict is based on.
  final int pairsUsed;

  /// Pairs the replay check left out.
  final int pairsDropped;

  /// One or two plain-English sentences: the answer.
  final String verdict;

  /// How sure we are and why, in one sentence.
  final String evidence;
}

/// Compares [before] and [after] runs of the same [recording].
///
/// `before[i]` and `after[i]` must have run back to back, in the order
/// before[0], after[0], before[1], after[1], ...
ProveResult prove({
  required ReplayTrace recording,
  required List<Run> before,
  required List<Run> after,
  required FrameBudget budget,
  ProvePolicy policy = const ProvePolicy(),
}) {
  if (before.length != after.length) {
    throw ArgumentError('before and after need the same number of runs');
  }
  final interleaved = [
    for (var i = 0; i < before.length; i++) ...[before[i], after[i]],
  ];
  final issues = checkReplays(
    recording,
    interleaved,
    policy: policy.replayCheck,
  );
  final slowerThread =
      median([for (final r in before) r.metrics.p90Raster]) >
          median([for (final r in before) r.metrics.p90Ui])
      ? Metric.p90Raster
      : Metric.p90Ui;

  ProveResult refuse(String why, {int used = 0}) => ProveResult(
    status: ProveStatus.cannotCompare,
    headline: slowerThread,
    comparisons: const {},
    issues: issues,
    notes: const [],
    pairsUsed: used,
    pairsDropped: before.length - used,
    verdict: "Can't compare these runs. $why",
    evidence: issues.isEmpty
        ? ''
        : 'Replay check: ${issues.length} problem${issues.length == 1 ? '' : 's'}.',
  );

  final blocking = issues.where((i) => i.problem.blocking).toList();
  if (blocking.isNotEmpty) {
    return refuse(
      "The replays didn't all do the same thing, so their numbers aren't "
      'comparable. ${blocking.first.message} Make the scenario repeatable '
      '(for example wait for data to load), then run it again.',
    );
  }

  final droppedPairs = {for (final i in issues) i.runIndex ~/ 2};
  final kept = [
    for (var i = 0; i < before.length; i++)
      if (!droppedPairs.contains(i)) i,
  ];
  if (kept.length < policy.minPairs) {
    return refuse(
      'Only ${kept.length} before/after '
      '${kept.length == 1 ? 'pair is' : 'pairs are'} usable and at least '
      '${policy.minPairs} are needed. '
      '${issues.isEmpty ? 'Run more pairs.' : '${issues.first.message} Keep the app on screen and uncovered (on a computer, put it beside the browser, not behind it), keep the machine idle, then run again.'}',
      used: kept.length,
    );
  }

  final comparisons = {
    for (final m in Metric.values)
      m: PairedComparison.of(
        [for (final i in kept) before[i].metrics.value(m)],
        [for (final i in kept) after[i].metrics.value(m)],
      ),
  };
  bool isClear(PairedComparison c) =>
      c.pValue < policy.maxPValue &&
      c.medianChangePct.abs() >= policy.minEffectPct;
  // A change usually hits one thread. Judge both, so a UI-thread fix isn't
  // missed just because the raster thread is the bigger number (found on
  // the example app, 2026-12-06).
  final clear =
      [
        for (final m in const [Metric.p90Ui, Metric.p90Raster])
          if (isClear(comparisons[m]!)) m,
      ]..sort(
        // By milliseconds, not percent: on a phone, a raster fix can make
        // the UI thread a few percent slower as the CPU clocks down. The
        // thread that moved the most time is the one users feel (found on
        // a vivo V2135, 2026-12-14).
        (a, b) =>
            _msChange(comparisons[b]!).compareTo(_msChange(comparisons[a]!)),
      );
  final headline = clear.isEmpty ? slowerThread : clear.first;
  final c = comparisons[headline]!;
  final other = clear.length > 1 ? comparisons[clear[1]]! : null;

  final notes = <String>[
    for (final i in issues) '${i.message} That pair was left out.',
    if (c.outlierPairs.isNotEmpty)
      '${c.outlierPairs.length} of ${c.pairs} pairs disagreed with the rest, '
          'probably because the machine got busy during them. The verdict '
          'uses the median, so they barely affect it.',
    ..._frameCountNotes(interleaved, policy.frameCountNotePct),
    if (other != null)
      'The ${clear[1].label} also changed: ${_signed(other.medianChangePct)} '
          '(${_ms(other.beforeMedian)} to ${_ms(other.afterMedian)}).',
  ];

  final status = clear.isEmpty
      ? ProveStatus.noClearChange
      : c.medianChangePct < 0
      ? ProveStatus.improved
      : ProveStatus.regressed;

  return ProveResult(
    status: status,
    headline: headline,
    comparisons: comparisons,
    issues: issues,
    notes: notes,
    pairsUsed: kept.length,
    pairsDropped: before.length - kept.length,
    verdict: _verdict(status, headline, c, budget, policy.minEffectPct),
    evidence:
        'Based on ${c.pairs} before/after pairs: ${c.faster} faster, '
        '${c.slower} slower'
        '${before.length > kept.length ? ' (${before.length - kept.length} left out by the replay check)' : ''}.',
  );
}

double _msChange(PairedComparison c) => (c.afterMedian - c.beforeMedian).abs();

String _verdict(
  ProveStatus status,
  Metric m,
  PairedComparison c,
  FrameBudget budget,
  double minEffectPct,
) {
  final b = c.beforeMedian, a = c.afterMedian, limit = budget.ms;
  final pct = _pct(c.medianChangePct.abs());
  final fromTo = '${m.label} from ${_ms(b)} to ${_ms(a)}';
  final budgetText = 'the ${_ms(limit)} budget';
  switch (status) {
    case ProveStatus.improved:
      if (b > limit && a <= limit) {
        return 'Fixed. Frames are $pct faster ($fromTo) and now fit '
            '$budgetText. Users should see smoother motion.';
      }
      if (a > limit) {
        return 'Frames are $pct faster ($fromTo) but still '
            '${_ms(a - limit)} over $budgetText, so users won\'t notice yet.';
      }
      return 'Frames are $pct faster ($fromTo). They already fit '
          '$budgetText, so users won\'t see a difference; you gained headroom.';
    case ProveStatus.regressed:
      if (a > limit && b <= limit) {
        return 'Frames are $pct slower ($fromTo) and now miss $budgetText. '
            'Users will likely see stutter.';
      }
      if (a > limit) {
        return 'Frames are $pct slower ($fromTo). They were already over '
            '$budgetText and now miss it by more.';
      }
      return 'Frames are $pct slower ($fromTo) but still fit $budgetText. '
          'Users won\'t see it yet; you lost headroom.';
    case ProveStatus.noClearChange:
      final agree = c.medianChangePct < 0 ? c.faster : c.slower;
      if (c.medianChangePct.abs() >= minEffectPct && agree * 4 >= c.pairs * 3) {
        return 'Not sure yet. Frames look $pct '
            '${c.medianChangePct < 0 ? 'faster' : 'slower'} ($fromTo) and '
            '$agree of ${c.pairs} pairs agree, but that is too few to rule '
            'out noise. Run more pairs to confirm.';
      }
      return 'No clear change. The typical pair changed by '
          '${_signed(c.medianChangePct)} and '
          '${c.faster} of ${c.pairs} pairs were faster, which is within '
          'normal run-to-run noise.';
    case ProveStatus.cannotCompare:
      return "Can't compare these runs.";
  }
}

List<String> _frameCountNotes(List<Run> runs, double limitPct) {
  final counts = [
    for (final r in runs)
      if (r.metrics.frameCount > 0) r.metrics.frameCount.toDouble(),
  ];
  final typical = median(counts);
  if (typical.isNaN) return const [];
  final odd = <int>[
    for (var i = 0; i < runs.length; i++)
      if (runs[i].metrics.frameCount > 0 &&
          percentChange(typical, runs[i].metrics.frameCount.toDouble()).abs() >
              limitPct)
        i + 1,
  ];
  if (odd.isEmpty) return const [];
  return [
    'Run${odd.length == 1 ? '' : 's'} ${odd.join(', ')} drew a different '
        'number of frames than usual (typical ${typical.round()}). Loading '
        'times or a busy machine can cause this; the replay itself matched.',
  ];
}

String _signed(double v) {
  final pct = _pct(v.abs());
  return pct == '0.0%' ? pct : '${v > 0 ? '+' : '-'}$pct';
}

String _ms(double v) => '${v.toStringAsFixed(2)} ms';

String _pct(double v) =>
    v < 10 ? '${v.toStringAsFixed(1)}%' : '${v.toStringAsFixed(0)}%';

/// One replay's frames (each labelled with its screen) and trace.
class ReplayFrames {
  /// One replay.
  const ReplayFrames({required this.frames, required this.trace});

  /// The frames drawn, each with its screen.
  final List<FrameSample> frames;

  /// What the replay did.
  final ReplayTrace trace;
}

/// Runs [prove] on the whole scenario and on each screen separately.
///
/// A fix usually touches one screen. Comparing the whole replay mixes in
/// unchanged screens, whose noise can hide the change: on the example app
/// (2026-12-06) a 20% faster home screen showed as "no clear change"
/// overall and as 6 of 6 pairs faster on its own.
///
/// The result's key `''` holds the whole scenario. Screens with fewer than
/// [minScreenFrames] frames in a typical run are skipped: too few frames
/// for a steady p90.
Map<String, ProveResult> proveEachScreen({
  required ReplayTrace recording,
  required List<ReplayFrames> before,
  required List<ReplayFrames> after,
  required FrameBudget budget,
  ProvePolicy policy = const ProvePolicy(),
  int minScreenFrames = 30,
}) {
  Run runOf(ReplayFrames r, String? screen) => Run(
    metrics: RunMetrics.fromFrames(
      screen == null
          ? r.frames
          : [
              for (final f in r.frames)
                if (f.route == screen) f,
            ],
      budget,
    ),
    trace: r.trace,
  );

  final results = <String, ProveResult>{
    '': prove(
      recording: recording,
      before: [for (final r in before) runOf(r, null)],
      after: [for (final r in after) runOf(r, null)],
      budget: budget,
      policy: policy,
    ),
  };
  final screens = <String>{
    for (final r in [...before, ...after])
      for (final f in r.frames)
        if (f.route != null) f.route!,
  };
  for (final screen in screens) {
    final b = [for (final r in before) runOf(r, screen)];
    final a = [for (final r in after) runOf(r, screen)];
    final typical = median([
      for (final r in [...b, ...a]) r.metrics.frameCount.toDouble(),
    ]);
    if (typical < minScreenFrames) continue;
    results[screen] = prove(
      recording: recording,
      before: b,
      after: a,
      budget: budget,
      policy: policy,
    );
  }
  return results;
}

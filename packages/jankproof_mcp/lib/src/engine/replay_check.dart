import 'frames.dart';
import 'stats.dart';

/// What happened during one replay, apart from frame times. Used to make
/// sure every replay did the same thing before comparing their numbers.
class ReplayTrace {
  /// A trace; the counters default to zero.
  const ReplayTrace({
    required this.screensOpened,
    required this.durationMs,
    this.waitedMs = 0,
    this.touchesBeforeReady = 0,
    this.backFailures = 0,
  });

  /// Route names in the order they were opened.
  final List<String> screensOpened;

  /// Wall time of the whole replay.
  final double durationMs;

  /// Time spent waiting for the app to be ready (loads to finish) before
  /// gestures. Varies run to run by design, so it's taken out of the
  /// duration check.
  final double waitedMs;

  /// Gestures sent while something was still loading. Any of these means
  /// the replay may have hit a spinner instead of the real content.
  final int touchesBeforeReady;

  /// Back taps that didn't close a page.
  final int backFailures;

  /// Duration without the waiting.
  double get activeMs => durationMs - waitedMs;
}

/// One measured replay: its frame numbers plus what it did.
class Run {
  /// One run.
  const Run({required this.metrics, required this.trace});

  /// Its frame numbers.
  final RunMetrics metrics;

  /// What it did.
  final ReplayTrace trace;
}

/// Ways a replay can differ from the recording.
enum ReplayProblem {
  /// The replay drew nothing: the app was hidden, minimised or asleep.
  noFrames(blocking: false),

  /// The replay opened different screens than the recording. The scenario
  /// doesn't replay the same way, so no run can be trusted.
  differentScreens(blocking: true),

  /// A gesture landed while the app was still loading.
  touchedBeforeReady(blocking: true),

  /// A Back tap didn't close the page.
  backFailed(blocking: true),

  /// The replay took noticeably longer or shorter (waits excluded): the
  /// machine was likely busy.
  durationChanged(blocking: false),

  /// The screen ran at a different refresh rate than the other runs.
  displayRateChanged(blocking: false);

  const ReplayProblem({required this.blocking});

  /// Blocking problems mean the scenario itself isn't repeatable, so no
  /// comparison is shown. Non-blocking ones only drop the affected pair.
  final bool blocking;
}

/// One problem the replay check found in one run.
class ReplayIssue {
  /// [problem] in run [runIndex], explained by [message].
  const ReplayIssue(this.runIndex, this.problem, this.message);

  /// Which run, counting from 0 in the order they ran.
  final int runIndex;

  /// What kind of problem.
  final ReplayProblem problem;

  /// Plain-English explanation for the user.
  final String message;

  @override
  String toString() => 'run $runIndex: $message';
}

/// How strict [checkReplays] is.
class ReplayCheckPolicy {
  /// A policy with the default tolerances.
  const ReplayCheckPolicy({
    this.durationTolerancePct = 5,
    this.displayRateTolerancePct = 10,
  });

  /// A replay may run this much longer or shorter (percent, waits
  /// excluded) than the recording.
  final double durationTolerancePct;

  /// A replay's display rate may differ this much (percent) from the
  /// typical run.
  final double displayRateTolerancePct;
}

/// Checks that every replay did the same thing as the [recording].
///
/// Principle 4: refuse to compare when replays don't match. The spike
/// showed why: with random loading times, 3 of 10 pure-timing replays
/// scrolled a spinner instead of the list.
List<ReplayIssue> checkReplays(
  ReplayTrace recording,
  List<Run> runs, {
  ReplayCheckPolicy policy = const ReplayCheckPolicy(),
}) {
  final issues = <ReplayIssue>[];
  final intervals = [
    for (final r in runs)
      if (r.metrics.frameCount > 1 && !r.metrics.displayIntervalMs.isNaN)
        r.metrics.displayIntervalMs,
  ];
  final typicalInterval = median(intervals);

  for (var i = 0; i < runs.length; i++) {
    final t = runs[i].trace;
    final m = runs[i].metrics;
    if (m.frameCount == 0) {
      issues.add(
        ReplayIssue(
          i,
          ReplayProblem.noFrames,
          'Run ${i + 1} drew no frames. The app window was probably hidden, '
          'minimised or the screen was asleep.',
        ),
      );
      continue;
    }
    if (!_sameList(t.screensOpened, recording.screensOpened)) {
      issues.add(
        ReplayIssue(
          i,
          ReplayProblem.differentScreens,
          'Run ${i + 1} opened ${_screens(t.screensOpened)} but the recording '
          'opened ${_screens(recording.screensOpened)}.',
        ),
      );
    }
    if (t.touchesBeforeReady > 0) {
      issues.add(
        ReplayIssue(
          i,
          ReplayProblem.touchedBeforeReady,
          'In run ${i + 1}, ${_count(t.touchesBeforeReady, 'gesture')} '
          'landed while the app was still loading.',
        ),
      );
    }
    if (t.backFailures > 0) {
      issues.add(
        ReplayIssue(
          i,
          ReplayProblem.backFailed,
          'In run ${i + 1}, ${_count(t.backFailures, 'Back tap')} '
          "didn't close the page.",
        ),
      );
    }
    final durChange = percentChange(recording.activeMs, t.activeMs);
    if (!durChange.isNaN && durChange.abs() > policy.durationTolerancePct) {
      issues.add(
        ReplayIssue(
          i,
          ReplayProblem.durationChanged,
          'Run ${i + 1} took ${durChange.abs().toStringAsFixed(0)}% '
          '${durChange > 0 ? 'longer' : 'less time'} than the recording '
          '(waiting for loads not counted). The machine was probably busy.',
        ),
      );
    }
    if (!typicalInterval.isNaN && !m.displayIntervalMs.isNaN) {
      final rateChange = percentChange(typicalInterval, m.displayIntervalMs);
      if (rateChange.abs() > policy.displayRateTolerancePct) {
        issues.add(
          ReplayIssue(
            i,
            ReplayProblem.displayRateChanged,
            'During run ${i + 1} the screen ran at about '
            '${m.measuredRefreshHz.round()} Hz, while the runs averaged '
            'about ${(1000 / typicalInterval).round()} Hz, so the screen '
            'changed speed between runs. On a computer this usually means '
            'the app window was covered (for example by the browser with '
            'DevTools) or not in focus; some screens also switch between '
            '60 and 120 Hz on their own.',
          ),
        );
      }
    }
  }
  return issues;
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _screens(List<String> s) => s.isEmpty ? 'no screens' : s.join(', ');

String _count(int n, String noun) => n == 1 ? '1 $noun' : '$n ${noun}s';

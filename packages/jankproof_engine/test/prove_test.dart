import 'package:jankproof_engine/jankproof_engine.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('replay check', () {
    test('identical replays pass', () {
      expect(checkReplays(recording, [run(), run(), run()]), isEmpty);
    });

    test('catches a replay that opened a different screen', () {
      final issues = checkReplays(recording, [
        run(),
        run(
          trace: const ReplayTrace(
            screensOpened: ['/', '/settings'],
            durationMs: 5000,
          ),
        ),
      ]);
      expect(issues.single.problem, ReplayProblem.differentScreens);
      expect(issues.single.runIndex, 1);
      expect(issues.single.message, contains('/settings'));
    });

    test('catches a gesture that hit a loading spinner', () {
      final issues = checkReplays(recording, [
        run(
          trace: const ReplayTrace(
            screensOpened: ['/', '/detail'],
            durationMs: 5000,
            touchesBeforeReady: 1,
          ),
        ),
      ]);
      expect(issues.single.problem, ReplayProblem.touchedBeforeReady);
      expect(issues.single.message, contains('1 gesture landed'));
    });

    test('waiting for loads does not count as a slower replay', () {
      final issues = checkReplays(recording, [
        run(
          trace: const ReplayTrace(
            screensOpened: ['/', '/detail'],
            durationMs: 5700,
            waitedMs: 700,
          ),
        ),
      ]);
      expect(issues, isEmpty);
    });

    test('flags a replay that ran slow without waiting', () {
      final issues = checkReplays(recording, [
        run(
          trace: const ReplayTrace(
            screensOpened: ['/', '/detail'],
            durationMs: 5600,
          ),
        ),
      ]);
      expect(issues.single.problem, ReplayProblem.durationChanged);
    });

    test('flags a run where the display dropped to 60 Hz', () {
      final issues = checkReplays(recording, [
        run(),
        run(),
        run(hz: 60, frames: 240),
      ]);
      expect(issues.single.problem, ReplayProblem.displayRateChanged);
      expect(issues.single.message, contains('60 Hz'));
    });

    test('flags a run that drew nothing', () {
      final issues = checkReplays(recording, [run(), run(frames: 0)]);
      expect(issues.single.problem, ReplayProblem.noFrames);
    });
  });

  group('paired comparison', () {
    test('a steady 10% fix is found in every pair', () {
      final c = PairedComparison.of(
        List.filled(10, 10.0),
        List.filled(10, 9.0),
      );
      expect(c.medianChangePct, closeTo(-10, 1e-9));
      expect(c.faster, 10);
      expect(c.pValue, lessThan(0.01));
      expect(c.outlierPairs, isEmpty);
    });

    test('flags the pair that straddled a load spike', () {
      // Spike 2026-12-05: 9 pairs near -10%, one at -1.3%.
      final before = [
        13.3,
        13.3,
        13.2,
        14.9,
        14.9,
        14.8,
        13.3,
        13.2,
        13.3,
        13.2,
      ];
      final after = [
        12.0,
        12.0,
        11.9,
        13.4,
        14.7,
        13.4,
        12.0,
        11.9,
        12.0,
        11.9,
      ];
      final c = PairedComparison.of(before, after);
      expect(c.outlierPairs, [4]);
      expect(c.medianChangePct, closeTo(-9.8, 0.3));
    });
  });

  group('prove', () {
    List<Run> repeat(int n, Run Function(int i) make) => [
      for (var i = 0; i < n; i++) make(i),
    ];

    test('10% faster but still over budget: users won\'t notice yet', () {
      // Spike day 1: p90 UI 9.28 ms -> 8.41 ms at 120 Hz.
      final r = prove(
        recording: recording,
        before: repeat(10, (_) => run(ui: 9.28)),
        after: repeat(10, (_) => run(ui: 8.41)),
        budget: budget120,
      );
      expect(r.status, ProveStatus.improved);
      expect(r.headline, Metric.p90Ui);
      expect(r.verdict, contains('9.4% faster'));
      expect(r.verdict, contains('0.08 ms over the 8.33 ms budget'));
      expect(r.verdict, contains("won't notice yet"));
      expect(
        r.evidence,
        'Based on 10 before/after pairs: 10 faster, 0 slower.',
      );
    });

    test('a fix that gets under budget says Fixed', () {
      final r = prove(
        recording: recording,
        before: repeat(10, (_) => run(ui: 9.28)),
        after: repeat(10, (_) => run(ui: 7.5)),
        budget: budget120,
      );
      expect(r.verdict, startsWith('Fixed.'));
      expect(r.verdict, contains('now fit the 8.33 ms budget'));
    });

    test('pairing survives the machine slowing down halfway', () {
      // Every run in pairs 3 to 6 is 12% slower (CPU load), true fix is 10%.
      double load(int i) => i >= 3 && i <= 6 ? 1.12 : 1.0;
      final r = prove(
        recording: recording,
        before: repeat(10, (i) => run(ui: 13.3 * load(i))),
        after: repeat(10, (i) => run(ui: 11.97 * load(i))),
        budget: budget120,
      );
      expect(r.status, ProveStatus.improved);
      expect(r.comparisons[Metric.p90Ui]!.medianChangePct, closeTo(-10, 0.01));
    });

    test('picks the raster thread when it is the slower one', () {
      final r = prove(
        recording: recording,
        before: repeat(8, (_) => run(ui: 3, raster: 12)),
        after: repeat(8, (_) => run(ui: 3, raster: 14)),
        budget: budget120,
      );
      expect(r.headline, Metric.p90Raster);
      expect(r.status, ProveStatus.regressed);
      expect(r.verdict, contains('17% slower'));
      expect(r.verdict, contains('already over'));
    });

    test('a slowdown that crosses the budget warns about stutter', () {
      final r = prove(
        recording: recording,
        before: repeat(8, (_) => run(ui: 7)),
        after: repeat(8, (_) => run(ui: 9)),
        budget: budget120,
      );
      expect(r.status, ProveStatus.regressed);
      expect(r.verdict, contains('now miss the 8.33 ms budget'));
    });

    test('noise is reported as no clear change', () {
      final wobble = [1.01, 0.99, 1.02, 0.98, 1.0, 1.01, 0.99, 1.02, 0.98, 1.0];
      final r = prove(
        recording: recording,
        before: repeat(10, (_) => run(ui: 8)),
        after: repeat(10, (i) => run(ui: 8 * wobble[i])),
        budget: budget120,
      );
      expect(r.status, ProveStatus.noClearChange);
      expect(r.verdict, startsWith('No clear change.'));
    });

    test('a consistent but tiny change is still no clear change', () {
      final r = prove(
        recording: recording,
        before: repeat(10, (_) => run(ui: 8)),
        after: repeat(10, (_) => run(ui: 7.9)),
        budget: budget120,
      );
      expect(r.status, ProveStatus.noClearChange);
    });

    test('refuses when a replay hit the loading spinner', () {
      const bad = ReplayTrace(
        screensOpened: ['/', '/detail'],
        durationMs: 5000,
        touchesBeforeReady: 1,
      );
      final r = prove(
        recording: recording,
        before: repeat(10, (i) => i == 3 ? run(ui: 9, trace: bad) : run(ui: 9)),
        after: repeat(10, (_) => run(ui: 8)),
        budget: budget120,
      );
      expect(r.status, ProveStatus.cannotCompare);
      expect(r.comparisons, isEmpty);
      expect(r.verdict, contains('still loading'));
    });

    test('drops a pair with a display-rate drop and still answers', () {
      final r = prove(
        recording: recording,
        before: repeat(10, (i) => run(ui: 10)),
        after: repeat(10, (i) => i == 4 ? run(ui: 9, hz: 60) : run(ui: 9)),
        budget: budget120,
      );
      expect(r.status, ProveStatus.improved);
      expect(r.pairsUsed, 9);
      expect(r.pairsDropped, 1);
      expect(r.notes.first, contains('left out'));
      expect(r.evidence, contains('1 left out by the replay check'));
    });

    test('refuses with too few usable pairs', () {
      final r = prove(
        recording: recording,
        before: repeat(5, (_) => run(ui: 10)),
        after: repeat(5, (_) => run(ui: 9)),
        budget: budget120,
      );
      expect(r.status, ProveStatus.cannotCompare);
      expect(r.verdict, contains('at least 6'));
    });

    test('mentions runs with an unusual frame count', () {
      final r = prove(
        recording: recording,
        before: repeat(8, (i) => run(ui: 10, frames: i == 2 ? 315 : 447)),
        after: repeat(8, (_) => run(ui: 9, frames: 447)),
        budget: budget120,
      );
      expect(r.notes.join(), contains('Run 5 drew a different number'));
    });

    test('verdict text has no em dashes', () {
      final r = prove(
        recording: recording,
        before: repeat(10, (_) => run(ui: 9.28)),
        after: repeat(10, (_) => run(ui: 8.41)),
        budget: budget120,
      );
      expect(r.verdict, isNot(contains('—')));
    });
  });
}

import 'package:jankproof_mcp/engine.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('percentile', () {
    test('interpolates between ranks like the spike', () {
      final v = <double>[1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
      expect(percentile(v, 50), 5.5);
      expect(percentile(v, 90), closeTo(9.1, 1e-9));
      expect(percentile(v, 0), 1);
      expect(percentile(v, 100), 10);
    });

    test('does not reorder the input', () {
      final v = <double>[3, 1, 2];
      percentile(v, 50);
      expect(v, [3, 1, 2]);
    });

    test('refuses p outside 0 to 100', () {
      for (final p in [-1.0, 100.5, double.nan]) {
        expect(
          () => percentile([1, 2], p),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              contains('between 0 and 100'),
            ),
          ),
        );
      }
    });

    test('is NaN for no values', () {
      expect(percentile([], 90).isNaN, isTrue);
      expect(Spread.of([]).median.isNaN, isTrue);
    });
  });

  test('median absolute deviation ignores one wild value', () {
    expect(medianAbsoluteDeviation([10, 10, 11, 9, 100]), 1);
  });

  test('spread reports the coefficient of variation', () {
    final s = Spread.of([9, 10, 11]);
    expect(s.median, 10);
    expect(s.min, 9);
    expect(s.max, 11);
    expect(s.cvPct, closeTo(8.165, 0.001));
  });

  group('sign test', () {
    test('10 of 10 agreeing is very unlikely by chance', () {
      expect(signTestPValue(0, 10), closeTo(0.00195, 0.00001));
    });

    test('6 of 6 passes p < 0.05 but 5 of 5 does not', () {
      expect(signTestPValue(6, 0), lessThan(0.05));
      expect(signTestPValue(5, 0), greaterThan(0.05));
    });

    test('an even split is no evidence at all', () {
      expect(signTestPValue(5, 5), 1);
      expect(signTestPValue(0, 0), 1);
    });
  });

  group('RunMetrics', () {
    test('counts janky frames against the budget', () {
      final frames = [
        ...steadyFrames(8, ui: 5),
        ...steadyFrames(2, ui: 9, startMicros: 8 * 8333),
      ];
      final m = RunMetrics.fromFrames(frames, budget120);
      expect(m.frameCount, 10);
      expect(m.jankyFrames, 2);
      expect(m.jankPct, 20);
    });

    test('a raster-only overrun is janky too', () {
      final m = RunMetrics.fromFrames(steadyFrames(4, raster: 12), budget120);
      expect(m.jankyFrames, 4);
    });

    test('measures the real display rate, not the reported one', () {
      // Flutter reports 120 Hz but the screen draws at 60 Hz.
      final m = RunMetrics.fromFrames(steadyFrames(100, hz: 60), budget120);
      expect(m.measuredRefreshHz, closeTo(60, 0.1));
    });

    test('ignores pauses when measuring the display rate', () {
      final frames = [
        ...steadyFrames(50),
        ...steadyFrames(50, startMicros: 2000000),
      ];
      final m = RunMetrics.fromFrames(frames, budget120);
      expect(m.measuredRefreshHz, closeTo(120, 0.1));
    });

    test('120 Hz gives an 8.33 ms budget', () {
      expect(budget120.ms, closeTo(8.333, 0.001));
      expect(const FrameBudget.fromRefreshRate(60).ms, closeTo(16.667, 0.001));
    });

    test('frames round-trip through JSON', () {
      const f = FrameSample(
        startMicros: 42,
        uiMs: 1.5,
        rasterMs: 2.5,
        route: '/a',
      );
      final back = FrameSample.fromJson(f.toJson());
      expect(back.startMicros, 42);
      expect(back.uiMs, 1.5);
      expect(back.rasterMs, 2.5);
      expect(back.route, '/a');
    });
  });

  group('warm-up', () {
    const policy = WarmupPolicy();

    test('always does the minimum', () {
      expect(policy.check([9.3]), WarmupState.notYet);
    });

    test('stops when the last two runs agree', () {
      expect(policy.check([12.0, 9.30, 9.28]), WarmupState.settled);
    });

    test('keeps going while runs still move', () {
      expect(policy.check([12.0, 10.5]), WarmupState.notYet);
    });

    test('needs at least two runs to compare', () {
      // ignore: prefer_const_constructors
      expect(() => WarmupPolicy(minRuns: 1).check([1, 2]), throwsA(anything));
      // ignore: prefer_const_constructors
      expect(() => WarmupPolicy(minRuns: 0), throwsA(anything));
    });

    test('gives up at the limit and says so', () {
      final s = policy.check([12, 11, 10, 9, 8, 7]);
      expect(s, WarmupState.gaveUp);
      expect(s.done, isTrue);
    });
  });
}

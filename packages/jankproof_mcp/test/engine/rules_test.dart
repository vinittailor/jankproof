import 'package:jankproof_mcp/engine.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// [janky] slow frames spread out among [total], so there is no streak.
List<FrameSample> mixed({
  required int total,
  required int janky,
  double ui = 12,
  double raster = 2,
  String? route,
}) {
  final every = total ~/ janky;
  return [
    for (var i = 0; i < total; i++)
      FrameSample(
        startMicros: i * 8333,
        uiMs: i % every == 0 && i ~/ every < janky ? ui : 2,
        rasterMs: i % every == 0 && i ~/ every < janky ? raster : 2,
        route: route,
      ),
  ];
}

List<Finding> analyze(
  List<FrameSample> f, {
  BuildMode mode = BuildMode.profile,
}) => analyzeFrames(f, budget: budget120, mode: mode);

void main() {
  test('R6: Debug mode blocks every timing finding', () {
    final f = analyze(steadyFrames(100, ui: 30), mode: BuildMode.debug);
    expect(f.single.rule, 'R6');
    expect(f.single.tryNext, contains('--profile'));
  });

  test('a smooth screen has no findings', () {
    expect(analyze(steadyFrames(500)), isEmpty);
  });

  test('a couple of slow frames are not worth a card', () {
    expect(analyze(mixed(total: 500, janky: 2)), isEmpty);
  });

  test('R1: UI thread too slow', () {
    final f = analyze(mixed(total: 200, janky: 30, route: '/feed'));
    expect(f.single.rule, 'R1');
    expect(f.single.where, '/feed');
    expect(f.single.severity, Severity.warning);
    expect(f.single.why, contains('30 of 200 frames (15%)'));
    expect(f.single.tryNext, contains('ListView.builder'));
  });

  test('R2: raster thread too slow, and points to the layer test', () {
    final f = analyze(mixed(total: 200, janky: 60, ui: 2, raster: 14));
    expect(f.single.rule, 'R2');
    expect(f.single.severity, Severity.critical);
    expect(f.single.where, 'Whole app');
    expect(f.single.tryNext, contains('layer test'));
  });

  test('R3: both threads', () {
    final f = analyze(mixed(total: 200, janky: 30, ui: 12, raster: 12));
    expect(f.single.rule, 'R3');
  });

  test('R4: sustained jank', () {
    final f = analyze([
      ...steadyFrames(100),
      ...steadyFrames(40, ui: 12, startMicros: 100 * 8333),
    ]);
    expect(f.map((x) => x.rule), containsAll(['R1', 'R4']));
    final r4 = f.firstWhere((x) => x.rule == 'R4');
    expect(r4.why, contains('40 frames in a row'));
    expect(r4.severity, Severity.critical);
  });

  test(
    'R4: the stutter lasts as long as its frames took, not their budget',
    () {
      final f = analyze([
        ...steadyFrames(100),
        ...steadyFrames(10, ui: 90, startMicros: 100 * 8333),
      ]);
      final r4 = f.firstWhere((x) => x.rule == 'R4');
      expect(r4.why, contains('about 0.9 s')); // 10 frames of 90 ms
    },
  );

  test('findings are sorted most severe first', () {
    final f = analyze([
      ...steadyFrames(400, route: '/a'),
      ...mixed(total: 100, janky: 8, route: '/a'),
      ...mixed(total: 100, janky: 50, route: '/b'),
    ]);
    expect(f.first.where, '/b');
  });

  test('R5: opening a screen stutters', () {
    final frames = [
      ...steadyFrames(120),
      ...steadyFrames(6, ui: 25, startMicros: 120 * 8333),
      ...steadyFrames(300, startMicros: 126 * 8333),
    ];
    final f = analyzeFrames(
      frames,
      budget: budget120,
      mode: BuildMode.profile,
      routeChanges: const [
        RouteChange(atMicros: 0, route: '/'),
        RouteChange(atMicros: 120 * 8333, route: '/detail'),
      ],
    );
    final r5 = f.firstWhere((x) => x.rule == 'R5');
    expect(r5.what, 'Opening /detail stutters');
    expect(r5.why, contains('worst 25.0 ms'));
    expect(r5.tryNext, contains('placeholder'));
    // The 6 slow frames belong to /detail, not the home screen.
    expect(f.where((x) => x.where == '/'), isEmpty);
  });

  test('assignRoutes labels frames by the screen open at the time', () {
    final labelled = assignRoutes(steadyFrames(4), const [
      RouteChange(atMicros: 8333 * 2, route: '/b'),
      RouteChange(atMicros: 0, route: '/a'),
    ]);
    expect(labelled.map((f) => f.route), ['/a', '/a', '/b', '/b']);
  });

  group('environment', () {
    test('E1: no frames', () {
      final f = checkEnvironment(
        isEmulator: false,
        frameCount: 0,
        reportedRefreshHz: 120,
      );
      expect(f.single.rule, 'E1');
    });

    test('E2: emulator warning', () {
      final f = checkEnvironment(
        isEmulator: true,
        frameCount: 100,
        reportedRefreshHz: 60,
        measuredRefreshHz: 60,
      );
      expect(f.single.rule, 'E2');
    });

    test('E3: screen slower than Flutter reports', () {
      final f = checkEnvironment(
        isEmulator: false,
        frameCount: 100,
        reportedRefreshHz: 120,
        measuredRefreshHz: 60,
      );
      expect(f.single.rule, 'E3');
      expect(f.single.what, contains('60 Hz, not 120 Hz'));
    });
  });

  test('no finding text uses em dashes', () {
    final all = [
      debugModeFinding,
      ...analyze(mixed(total: 200, janky: 60, ui: 12, raster: 14)),
      ...checkEnvironment(
        isEmulator: true,
        frameCount: 0,
        reportedRefreshHz: 120,
      ),
    ];
    for (final f in all) {
      for (final s in [f.what, f.why, f.tryNext]) {
        expect(s, isNot(contains('—')), reason: f.rule);
      }
    }
  });

  test('L1: leak cards name the objects and the fix', () {
    final f = leakFindings({
      '/detail': {'AnimationController': 1, 'TextEditingController': 2},
      '/clean': {},
    });
    expect(f.single.rule, 'L1');
    expect(f.single.what, '/detail left 3 objects undisposed');
    expect(
      f.single.why,
      contains(
        '1 AnimationController and 2 TextEditingController objects were',
      ),
    );
    expect(f.single.tryNext, contains('dispose()'));
  });

  test('frames labelled by the app keep their screens', () {
    final frames = [
      ...steadyFrames(50, ui: 12, route: '/a'),
      ...steadyFrames(50, startMicros: 50 * 8333, route: '/b'),
    ];
    final f = analyzeFrames(
      frames,
      budget: budget120,
      mode: BuildMode.profile,
      routeChanges: const [RouteChange(atMicros: 0, route: '/b')],
    );
    expect(f.where((x) => x.rule == 'R1').single.where, '/a');
  });
}

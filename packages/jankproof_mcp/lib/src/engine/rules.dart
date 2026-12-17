import 'frames.dart';

/// How the app was built. Only profile builds give real timings.
enum BuildMode {
  /// `flutter run` (the default): unoptimised, timings look much slower.
  debug,

  /// `flutter run --profile`: optimised like release, with tooling on.
  profile,

  /// `flutter run --release`: what users get; no VM service to measure.
  release,
}

/// How much a finding matters, lowest first.
enum Severity {
  /// Worth knowing; users probably don't notice.
  info,

  /// Users likely notice.
  warning,

  /// Users certainly notice, or the numbers can't be trusted.
  critical,
}

/// One finding card. Principle 5: every finding answers What, Where, Why
/// and what to try next.
class Finding {
  /// A finding card.
  const Finding({
    required this.rule,
    required this.severity,
    required this.what,
    required this.where,
    required this.why,
    required this.tryNext,
    this.evidence = const {},
  });

  /// R1 to R6, or an environment check id (E1 to E3).
  final String rule;

  /// How much it matters.
  final Severity severity;

  /// What is wrong, in one short sentence without a full stop.
  final String what;

  /// The screen it happened on, `Whole app` or `Device`.
  final String where;

  /// Why it matters, with the measured numbers.
  final String why;

  /// What to try next.
  final String tryNext;

  /// The numbers behind the finding, for the card's details.
  final Map<String, num> evidence;

  @override
  String toString() => '[$rule ${severity.name}] $what';
}

/// A screen change, for transition jank (R5).
class RouteChange {
  /// A screen change at [atMicros] to [route].
  const RouteChange({required this.atMicros, required this.route});

  /// When the screen opened, on the same clock as [FrameSample.startMicros].
  final int atMicros;

  /// The route name of the screen that opened.
  final String route;
}

/// Thresholds for [analyzeFrames]. The defaults suit most apps.
class RulesPolicy {
  /// A policy; every threshold has a default.
  const RulesPolicy({
    this.minJankyFrames = 3,
    this.minJankPct = 5,
    this.warningJankPct = 10,
    this.criticalJankPct = 25,
    this.dominantSharePct = 70,
    this.sustainedFrames = 10,
    this.transitionWindowMs = 500,
    this.minTransitionJank = 3,
  });

  /// Below either of these a screen gets no finding: a few slow frames are
  /// normal (first frame, shader warm-up).
  final int minJankyFrames;

  /// See [minJankyFrames]: the share of frames over budget, in percent.
  final double minJankPct;

  /// At this share of frames over budget (percent) a finding is a warning.
  final double warningJankPct;

  /// At this share of frames over budget (percent) a finding is critical.
  final double criticalJankPct;

  /// R1/R2 apply when this share of janky frames is over budget on only
  /// one thread; otherwise R3 (both).
  final double dominantSharePct;

  /// R4: this many janky frames in a row.
  final int sustainedFrames;

  /// R5: janky frames within this long after a screen opens.
  final double transitionWindowMs;

  /// R5: at least this many janky frames inside [transitionWindowMs].
  final int minTransitionJank;
}

/// Labels each frame with the screen that was open when it started.
/// Frames before the first change keep their own route.
List<FrameSample> assignRoutes(
  List<FrameSample> frames,
  List<RouteChange> changes,
) {
  final sorted = List.of(changes)
    ..sort((a, b) => a.atMicros.compareTo(b.atMicros));
  final result = <FrameSample>[];
  var next = 0;
  String? current;
  for (final f in frames) {
    while (next < sorted.length && sorted[next].atMicros <= f.startMicros) {
      current = sorted[next++].route;
    }
    result.add(current == null ? f : f.withRoute(current));
  }
  return result;
}

/// Turns frames into finding cards.
///
/// R6 (Debug mode) comes first and stops everything else: Debug timings
/// are several times slower than real ones (principle 2).
List<Finding> analyzeFrames(
  List<FrameSample> frames, {
  required FrameBudget budget,
  required BuildMode mode,
  List<RouteChange> routeChanges = const [],
  RulesPolicy policy = const RulesPolicy(),
}) {
  if (mode == BuildMode.debug) return [debugModeFinding];

  // Frames from the app side already carry their screen (including going
  // Back), so only unlabelled frames are labelled from the changes.
  final labelled = routeChanges.isEmpty || frames.any((f) => f.route != null)
      ? frames
      : assignRoutes(frames, routeChanges);
  final byScreen = <String, List<FrameSample>>{};
  for (final f in labelled) {
    (byScreen[f.route ?? _unknownScreen] ??= []).add(f);
  }

  final findings = <Finding>[];
  for (final entry in byScreen.entries) {
    findings.addAll(_screenFindings(entry.key, entry.value, budget, policy));
  }
  findings.addAll(_transitionFindings(labelled, routeChanges, budget, policy));
  findings.sort((a, b) => b.severity.index.compareTo(a.severity.index));
  return findings;
}

const _unknownScreen = 'this app';

/// The R6 card: the app runs in Debug mode, so no timing can be trusted.
const debugModeFinding = Finding(
  rule: 'R6',
  severity: Severity.critical,
  what: 'Running in Debug mode, so timings are not real',
  where: 'Whole app',
  why:
      'Debug builds run unoptimised code with extra checks, so frames look '
      'several times slower than users will ever see. Jank found here may '
      'not exist, and real jank can hide.',
  tryNext:
      'Run the app with "flutter run --profile" (on a real phone if you '
      'can), then measure again.',
);

List<Finding> _screenFindings(
  String screen,
  List<FrameSample> frames,
  FrameBudget budget,
  RulesPolicy p,
) {
  final janky = frames.where((f) => f.isJanky(budget)).toList();
  final jankPct = janky.length * 100 / frames.length;
  if (janky.length < p.minJankyFrames || jankPct < p.minJankPct) {
    return const [];
  }
  final uiOnly = janky
      .where((f) => f.uiMs > budget.ms && f.rasterMs <= budget.ms)
      .length;
  final rasterOnly = janky
      .where((f) => f.rasterMs > budget.ms && f.uiMs <= budget.ms)
      .length;
  final uiShare = uiOnly * 100 / janky.length;
  final rasterShare = rasterOnly * 100 / janky.length;
  final severity = jankPct >= p.criticalJankPct
      ? Severity.critical
      : jankPct >= p.warningJankPct
      ? Severity.warning
      : Severity.info;
  final known = screen != _unknownScreen;
  final where = known ? screen : 'Whole app';
  final onWhere = known ? ' on $screen' : '';
  final missed =
      '${janky.length} of ${frames.length} frames '
      '(${jankPct.toStringAsFixed(0)}%) took longer than the '
      '${budget.ms.toStringAsFixed(2)} ms budget';
  final evidence = <String, num>{
    'frames': frames.length,
    'jankyFrames': janky.length,
    'jankPct': jankPct,
    'uiOnlyPct': uiShare,
    'rasterOnlyPct': rasterShare,
    'budgetMs': budget.ms,
  };

  final findings = <Finding>[];
  if (uiShare >= p.dominantSharePct) {
    findings.add(
      Finding(
        rule: 'R1',
        severity: severity,
        what: 'The UI thread is too slow$onWhere',
        where: where,
        why:
            '$missed. In ${_share(uiShare)} the UI thread '
            '(your Dart code: build, layout and paint) was the slow part; '
            'the raster thread kept up.',
        tryNext:
            'Look for heavy work in build methods on this screen: long lists '
            'built all at once instead of with ListView.builder, sorting or '
            'parsing data during build, or large parts of the tree '
            'rebuilding on every change. Move that work out of build, cache '
            'it, or run it in an isolate.',
        evidence: evidence,
      ),
    );
  } else if (rasterShare >= p.dominantSharePct) {
    findings.add(
      Finding(
        rule: 'R2',
        severity: severity,
        what: 'The raster (GPU) thread is too slow$onWhere',
        where: where,
        why:
            '$missed. In ${_share(rasterShare)} the '
            'raster thread, which turns your widgets into pixels, was the '
            'slow part; your Dart code kept up.',
        tryNext:
            'Costly visual effects are the usual cause: Opacity, clips with '
            'anti-aliasing, BackdropFilter blur, shadows, or anything that '
            'calls saveLayer. Find out which one it is before changing code '
            'with a layer test: turn one effect off behind JankProof.isAfter '
            'and prove the change, then try the next.',
        evidence: evidence,
      ),
    );
  } else {
    findings.add(
      Finding(
        rule: 'R3',
        severity: severity,
        what: 'Both threads are too slow$onWhere',
        where: where,
        why:
            '$missed. The UI thread alone was slow in '
            '${uiShare.toStringAsFixed(0)}% of them, the raster thread alone '
            'in ${rasterShare.toStringAsFixed(0)}%, and both in the rest.',
        tryNext:
            'Fix the UI thread first (heavy build work), since it delays '
            'every frame, then do a layer test for the raster side: turn one '
            'effect off behind JankProof.isAfter and prove the change.',
        evidence: evidence,
      ),
    );
  }

  final streak = _longestStreak(frames, budget);
  if (streak.length >= p.sustainedFrames) {
    final seconds = streak.fold(0.0, (t, f) => t + f.slowestMs) / 1000;
    findings.add(
      Finding(
        rule: 'R4',
        severity: Severity.critical,
        what: '${known ? screen : 'The app'} stutters without a break',
        where: where,
        why:
            '${streak.length} frames in a row missed the budget (about '
            '${seconds.toStringAsFixed(1)} s of continuous stutter). Users '
            'see this as the screen freezing or dragging, not as a single '
            'hiccup.',
        tryNext:
            'This usually happens while scrolling or animating. Reproduce '
            'that movement, record it, and use Prove to check each fix.',
        evidence: {'longestStreak': streak.length, 'budgetMs': budget.ms},
      ),
    );
  }
  return findings;
}

String _share(double pct) =>
    pct >= 100 ? 'all of them' : '${pct.toStringAsFixed(0)}% of them';

List<FrameSample> _longestStreak(List<FrameSample> frames, FrameBudget budget) {
  var bestEnd = 0, best = 0, current = 0;
  for (var i = 0; i < frames.length; i++) {
    current = frames[i].isJanky(budget) ? current + 1 : 0;
    if (current > best) {
      best = current;
      bestEnd = i + 1;
    }
  }
  return frames.sublist(bestEnd - best, bestEnd);
}

List<Finding> _transitionFindings(
  List<FrameSample> frames,
  List<RouteChange> changes,
  FrameBudget budget,
  RulesPolicy p,
) {
  final findings = <Finding>[];
  final window = (p.transitionWindowMs * 1000).round();
  for (final c in changes) {
    final inWindow = frames.where(
      (f) => f.startMicros >= c.atMicros && f.startMicros < c.atMicros + window,
    );
    final janky = inWindow.where((f) => f.isJanky(budget)).toList();
    if (janky.length < p.minTransitionJank) continue;
    final worst = janky
        .map((f) => f.uiMs > f.rasterMs ? f.uiMs : f.rasterMs)
        .reduce((a, b) => a > b ? a : b);
    final uiSlower =
        janky.where((f) => f.uiMs > f.rasterMs).length * 2 >= janky.length;
    findings.add(
      Finding(
        rule: 'R5',
        severity: Severity.warning,
        what: 'Opening ${c.route} stutters',
        where: c.route,
        why:
            '${janky.length} of the first ${inWindow.length} frames after '
            '${c.route} opened missed the budget (worst '
            '${worst.toStringAsFixed(1)} ms), mostly on the '
            '${uiSlower ? 'UI' : 'raster'} thread. The page transition '
            'animation looks choppy.',
        tryNext: uiSlower
            ? 'The first build of this screen is expensive. Show a light '
                  'placeholder first and build the heavy parts after the '
                  'transition, or start loading data before navigating.'
            : 'The first frames of this screen are costly to draw, often '
                  'because effects or images appear for the first time. Do a '
                  'layer test on this screen: turn one effect off behind '
                  'JankProof.isAfter and prove the change.',
        evidence: {
          'jankyFrames': janky.length,
          'framesInWindow': inWindow.length,
          'worstMs': worst,
        },
      ),
    );
  }
  return findings;
}

/// Problems with where the numbers come from, shown above the findings.
List<Finding> checkEnvironment({
  required bool isEmulator,
  required int frameCount,
  required double reportedRefreshHz,
  double? measuredRefreshHz,
}) {
  return [
    if (frameCount == 0)
      const Finding(
        rule: 'E1',
        severity: Severity.critical,
        what: 'The app is not drawing any frames',
        where: 'Whole app',
        why:
            'No frames arrived. The app window is probably hidden or '
            'minimised, or the device screen is off.',
        tryNext:
            'Bring the app to the front, wake the screen, and interact with '
            'it. Frames appear here as soon as the app draws.',
      ),
    if (isEmulator)
      const Finding(
        rule: 'E2',
        severity: Severity.warning,
        what: 'This is an emulator, so timings are not like a real phone',
        where: 'Device',
        why:
            "Emulators draw with your computer's graphics and are often "
            'limited by them. In our tests even a simple list missed the '
            'budget on the raster thread in an emulator. Before/after '
            'comparisons still work, but absolute numbers mislead.',
        tryNext:
            'For real numbers, run with "flutter run --profile" on a real '
            'phone, ideally a mid-range one.',
      ),
    if (measuredRefreshHz != null &&
        !measuredRefreshHz.isNaN &&
        frameCount > 0 &&
        (measuredRefreshHz - reportedRefreshHz).abs() / reportedRefreshHz >
            0.15)
      Finding(
        rule: 'E3',
        severity: Severity.info,
        what:
            'The screen is running at ${measuredRefreshHz.round()} Hz, not '
            '${reportedRefreshHz.round()} Hz',
        where: 'Device',
        why:
            'Flutter reports ${reportedRefreshHz.round()} Hz but frames '
            'arrive at about ${measuredRefreshHz.round()} Hz. Power saving, '
            'a variable refresh rate or an unfocused window can cause this.',
        tryNext:
            'Keep the app window focused and the device plugged in while '
            'measuring, so every run gets the same refresh rate.',
        evidence: {
          'reportedHz': reportedRefreshHz,
          'measuredHz': measuredRefreshHz,
        },
      ),
  ];
}

/// Leak cards: per closed screen, the objects it created and never
/// disposed (from the app's leak tracking, Debug mode only).
List<Finding> leakFindings(Map<String, Map<String, int>> leaksByScreen) => [
  for (final MapEntry(key: screen, value: objects) in leaksByScreen.entries)
    if (objects.isNotEmpty)
      Finding(
        rule: 'L1',
        severity: Severity.warning,
        what: '$screen left ${_objects(objects)} undisposed',
        where: screen,
        why:
            'After $screen closed, ${_list(objects)} '
            '${objects.values.fold(0, (a, b) => a + b) == 1 ? 'was' : 'were'} '
            'never disposed. Undisposed controllers keep listeners, timers or '
            'animations alive, and memory grows each time the screen opens.',
        tryNext:
            'In the State class of $screen, call dispose() on each of these in '
            'your dispose() method (before super.dispose()). Objects you '
            'create in build() are recreated on every rebuild; create them '
            'in initState() instead.',
        evidence: objects,
      ),
];

String _objects(Map<String, int> objects) {
  final total = objects.values.fold(0, (a, b) => a + b);
  return total == 1 ? '1 object' : '$total objects';
}

String _list(Map<String, int> objects) {
  final parts = [
    for (final MapEntry(key: type, value: n) in objects.entries)
      n == 1 ? '1 $type' : '$n $type objects',
  ];
  if (parts.length == 1) return parts.single;
  return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
}

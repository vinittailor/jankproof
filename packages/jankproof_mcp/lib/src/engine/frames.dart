import 'stats.dart';

/// One drawn frame.
///
/// Comes from `FrameTiming` on the app side or the `Flutter.Frame` VM
/// service event in zero-config mode. All times on one clock.
class FrameSample {
  /// One frame's times.
  const FrameSample({
    required this.startMicros,
    required this.uiMs,
    required this.rasterMs,
    this.route,
  });

  /// Reads the app side's JSON (`start`, `ui`, `raster`, `route`).
  factory FrameSample.fromJson(Map<String, Object?> json) => FrameSample(
    startMicros: (json['start'] as num).toInt(),
    uiMs: (json['ui'] as num).toDouble(),
    rasterMs: (json['raster'] as num).toDouble(),
    route: json['route'] as String?,
  );

  /// When the frame's vsync started, in microseconds.
  final int startMicros;

  /// UI thread time (build, layout, paint recording): the app's Dart code.
  final double uiMs;

  /// Raster thread time: turning layers into pixels on the GPU.
  final double rasterMs;

  /// The screen that was open, if known.
  final String? route;

  /// A frame is janky when either thread took longer than the budget.
  /// Same definition as DevTools.
  bool isJanky(FrameBudget budget) => uiMs > budget.ms || rasterMs > budget.ms;

  /// The slower thread's time. Added up over frames in a row, it is about
  /// how long they took: the threads overlap, so the slower one sets the pace.
  double get slowestMs => uiMs > rasterMs ? uiMs : rasterMs;

  /// The same frame labelled with [route].
  FrameSample withRoute(String? route) => FrameSample(
    startMicros: startMicros,
    uiMs: uiMs,
    rasterMs: rasterMs,
    route: route,
  );

  /// The JSON [FrameSample.fromJson] reads.
  Map<String, Object?> toJson() => {
    'start': startMicros,
    'ui': uiMs,
    'raster': rasterMs,
    if (route != null) 'route': route,
  };
}

/// Time each frame may take, from the display's refresh rate.
/// Never hard-coded: 60 Hz gives 16.67 ms, 120 Hz gives 8.33 ms.
class FrameBudget {
  /// The budget for a display running at [refreshHz].
  const FrameBudget.fromRefreshRate(this.refreshHz) : ms = 1000 / refreshHz;

  /// Display refresh rate in Hz.
  final double refreshHz;

  /// Milliseconds each frame may take.
  final double ms;
}

/// The numbers a run can be compared on. Percentiles, never janky-frame
/// counts: a 10% speed-up can leave the count unchanged (DECISIONS
/// 2026-12-05).
enum Metric {
  /// Median UI thread time.
  p50Ui('median UI time'),

  /// 90th percentile UI thread time.
  p90Ui('p90 UI time'),

  /// Median raster thread time.
  p50Raster('median raster time'),

  /// 90th percentile raster thread time.
  p90Raster('p90 raster time');

  const Metric(this.label);

  /// Plain-English name for verdicts.
  final String label;

  /// True for the UI thread metrics.
  bool get isUi => this == p50Ui || this == p90Ui;
}

/// Numbers for one run (one replay of a scenario, or one live window).
class RunMetrics {
  RunMetrics._({
    required this.frameCount,
    required this.jankyFrames,
    required this.spanMs,
    required this.displayIntervalMs,
    required this.p50Ui,
    required this.p90Ui,
    required this.p50Raster,
    required this.p90Raster,
  });

  /// Gaps above this are pauses (nothing to draw), not display ticks.
  static const double maxDisplayGapMs = 50;

  /// Measures [frames] against [budget].
  factory RunMetrics.fromFrames(List<FrameSample> frames, FrameBudget budget) {
    final ui = [for (final f in frames) f.uiMs];
    final raster = [for (final f in frames) f.rasterMs];
    final gaps = <double>[];
    for (var i = 1; i < frames.length; i++) {
      final g = (frames[i].startMicros - frames[i - 1].startMicros) / 1000;
      if (g > 0 && g <= maxDisplayGapMs) gaps.add(g);
    }
    return RunMetrics._(
      frameCount: frames.length,
      jankyFrames: frames.where((f) => f.isJanky(budget)).length,
      spanMs: frames.length < 2
          ? 0
          : (frames.last.startMicros - frames.first.startMicros) / 1000,
      displayIntervalMs: median(gaps),
      p50Ui: percentile(ui, 50),
      p90Ui: percentile(ui, 90),
      p50Raster: percentile(raster, 50),
      p90Raster: percentile(raster, 90),
    );
  }

  /// Frames drawn.
  final int frameCount;

  /// Frames over budget on either thread.
  final int jankyFrames;

  /// First to last frame of the run.
  final double spanMs;

  /// Median time between back-to-back frames: the display rate the screen
  /// really ran at. 8.3 ms is 120 Hz, 16.7 ms is 60 Hz. Windows can drop to
  /// 60 Hz while Flutter still reports 120 Hz.
  final double displayIntervalMs;

  /// Median UI thread time in ms. NaN with no frames.
  final double p50Ui;

  /// 90th percentile UI thread time in ms. NaN with no frames.
  final double p90Ui;

  /// Median raster thread time in ms. NaN with no frames.
  final double p50Raster;

  /// 90th percentile raster thread time in ms. NaN with no frames.
  final double p90Raster;

  /// The real refresh rate, from [displayIntervalMs]. NaN with no gaps.
  double get measuredRefreshHz => 1000 / displayIntervalMs;

  /// Share of frames over budget, in percent (0 with no frames).
  double get jankPct => frameCount == 0 ? 0 : jankyFrames * 100 / frameCount;

  /// The value of [m].
  double value(Metric m) => switch (m) {
    Metric.p50Ui => p50Ui,
    Metric.p90Ui => p90Ui,
    Metric.p50Raster => p50Raster,
    Metric.p90Raster => p90Raster,
  };
}

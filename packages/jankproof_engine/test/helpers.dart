import 'package:jankproof_engine/jankproof_engine.dart';

const budget120 = FrameBudget.fromRefreshRate(120);

/// [count] back-to-back frames at [hz], every one with the same times.
List<FrameSample> steadyFrames(
  int count, {
  double ui = 2,
  double raster = 2,
  double hz = 120,
  int startMicros = 0,
  String? route,
}) {
  final gap = (1e6 / hz).round();
  return [
    for (var i = 0; i < count; i++)
      FrameSample(
        startMicros: startMicros + i * gap,
        uiMs: ui,
        rasterMs: raster,
        route: route,
      ),
  ];
}

const recording = ReplayTrace(
  screensOpened: ['/', '/detail'],
  durationMs: 5000,
);

/// A run whose percentiles all equal [ui] / [raster].
Run run({
  double ui = 2,
  double raster = 2,
  int frames = 480,
  double hz = 120,
  ReplayTrace trace = recording,
}) => Run(
  metrics: RunMetrics.fromFrames(
    steadyFrames(frames, ui: ui, raster: raster, hz: hz),
    budget120,
  ),
  trace: trace,
);

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'link.dart';

/// One row of the per-screen table.
class ScreenSummary {
  const ScreenSummary({
    required this.screen,
    required this.frames,
    required this.janky,
    required this.worstMs,
    required this.cause,
  });

  final String screen;
  final int frames;
  final int janky;
  final double worstMs;

  /// Which thread missed the budget most: `UI`, `Raster`, `Both` or `None`.
  final String cause;

  double get jankPct => frames == 0 ? 0 : janky * 100 / frames;
}

/// Keeps the recent frames and turns them into the Live and Findings views.
class LiveController extends ChangeNotifier {
  LiveController(this.link, this.info, {this.maxFrames = 3600}) {
    _subs = [
      link.frames.listen(_onFrames),
      link.screenOpened.listen((c) {
        if (paused) return;
        screenChanges.add(c);
        _trim();
        _dirty = true;
      }),
      link.leaks.listen((l) {
        final total = leaks.putIfAbsent(l.$1, () => {});
        l.$2.forEach((k, v) => total[k] = (total[k] ?? 0) + v);
        _dirty = true;
      }),
    ];
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (_dirty) _recompute();
    });
  }

  final AppLink link;
  final AppInfo info;

  /// About 30 s at 120 Hz.
  final int maxFrames;

  final List<FrameSample> frames = [];
  final List<RouteChange> screenChanges = [];
  final Map<String, Map<String, int>> leaks = {};

  List<ScreenSummary> screens = const [];
  List<Finding> findings = const [];

  /// While Prove replays, its frames are not live use: ignore them.
  bool paused = false;

  late final List<StreamSubscription<Object?>> _subs;
  late final Timer _timer;
  bool _dirty = false;

  /// The refresh rate the user picked, or null to use the app's own.
  double? overrideHz;

  /// Rate the frames actually arrive at while things move, or null when
  /// there aren't enough moving frames to tell.
  double? measuredHz;

  FrameBudget get budget => overrideHz == null
      ? info.budget
      : FrameBudget.fromRefreshRate(overrideHz!);

  /// Judge frames against [hz] instead of the app's reported rate (null
  /// goes back to the app's rate).
  void setBudgetHz(double? hz) {
    overrideHz = hz;
    _recompute();
  }

  final _code = <int, Future<FrameCode>>{};

  /// Where [frame]'s UI time went in the app's code (cached per frame).
  Future<FrameCode> codeFor(FrameSample frame) {
    final key = frame.startMicros;
    return _code[key] ??= link.frameCode(frame).catchError((Object e) {
      _code.remove(key); // let the user try again
      throw e;
    });
  }

  void _onFrames(List<FrameSample> batch) {
    if (paused) return;
    frames.addAll(batch);
    if (frames.length > maxFrames) {
      frames.removeRange(0, frames.length - maxFrames);
      _trim();
    }
    _dirty = true;
  }

  /// Keeps [screenChanges] and the code cache in step with [frames]: what
  /// belongs only to dropped frames goes too.
  void _trim() {
    if (frames.isNotEmpty) {
      final first = frames.first.startMicros;
      // Keep the last change before the first frame: it says which screen
      // that frame was on.
      var before = 0;
      while (before + 1 < screenChanges.length &&
          screenChanges[before + 1].atMicros <= first) {
        before++;
      }
      if (before > 0) screenChanges.removeRange(0, before);
      _code.removeWhere((start, _) => start < first);
    }
    // Never more changes than frames, whatever the clocks say.
    if (screenChanges.length > maxFrames) {
      screenChanges.removeRange(0, screenChanges.length - maxFrames);
    }
    if (_code.length > maxFrames) _code.clear();
  }

  void clear() {
    frames.clear();
    _code.clear();
    screenChanges.clear();
    _recompute();
  }

  void _recompute() {
    _dirty = false;
    screens = summarize(frames, budget);
    final recent = frames.length > 300
        ? frames.sublist(frames.length - 300)
        : frames;
    measuredHz = recent.length > 30
        ? RunMetrics.fromFrames(recent, budget).measuredRefreshHz
        : null;
    findings = [
      // An idle Flutter app draws nothing, so "no frames" (E1) is normal
      // here; replays check for it themselves.
      ...checkEnvironment(
        isEmulator: info.isEmulator ?? false,
        frameCount: frames.length,
        reportedRefreshHz: info.refreshHz,
        measuredRefreshHz: measuredHz,
      ).where((f) => f.rule != 'E1'),
      ...analyzeFrames(
        frames,
        budget: budget,
        mode: info.buildMode,
        routeChanges: screenChanges,
      ),
      ...leakFindings(leaks),
    ];
    notifyListeners();
  }

  static List<ScreenSummary> summarize(
    List<FrameSample> frames,
    FrameBudget budget,
  ) {
    // With screen names (app uses the API), unnamed frames are the blank
    // frames JankProof draws while restarting the app: leave them out.
    // Without names (zero-config), everything goes in one row.
    final named = frames.any((f) => f.route != null);
    final byScreen = <String, List<FrameSample>>{};
    for (final f in frames) {
      if (named && f.route == null) continue;
      (byScreen[f.route ?? 'All frames'] ??= []).add(f);
    }
    return [
      for (final MapEntry(key: screen, value: list) in byScreen.entries)
        _summary(screen, list, budget),
    ]..sort((a, b) => b.jankPct.compareTo(a.jankPct));
  }

  static ScreenSummary _summary(
    String screen,
    List<FrameSample> list,
    FrameBudget budget,
  ) {
    var ui = 0, raster = 0, both = 0;
    var worst = 0.0;
    for (final f in list) {
      final u = f.uiMs > budget.ms, r = f.rasterMs > budget.ms;
      if (u && r) {
        both++;
      } else if (u) {
        ui++;
      } else if (r) {
        raster++;
      }
      final t = f.uiMs > f.rasterMs ? f.uiMs : f.rasterMs;
      if (t > worst) worst = t;
    }
    final janky = ui + raster + both;
    final cause = janky == 0
        ? 'None'
        : ui >= janky * 0.7
        ? 'UI'
        : raster >= janky * 0.7
        ? 'Raster'
        : 'Both';
    return ScreenSummary(
      screen: screen,
      frames: list.length,
      janky: janky,
      worstMs: worst,
      cause: cause,
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

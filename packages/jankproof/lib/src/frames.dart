import 'dart:async';
import 'dart:ui' show FrameTiming, FramePhase;

import 'package:flutter/scheduler.dart';

/// One frame as sent to DevTools. Same JSON shape as the engine's
/// `FrameSample`: `{start, ui, raster, route?}`.
class FrameRecord {
  const FrameRecord(this.startMicros, this.uiMs, this.rasterMs, this.route);

  factory FrameRecord.fromTiming(FrameTiming t, String? route) => FrameRecord(
    t.timestampInMicroseconds(FramePhase.vsyncStart),
    t.buildDuration.inMicroseconds / 1000,
    t.rasterDuration.inMicroseconds / 1000,
    route,
  );

  final int startMicros;
  final double uiMs;
  final double rasterMs;
  final String? route;

  Map<String, Object> toJson() => {
    'start': startMicros,
    'ui': uiMs,
    'raster': rasterMs,
    'route': ?route,
  };
}

/// Receives frame timings from the engine and hands them out: every batch
/// to [onBatch] (live view), and frames inside a window to whoever opened
/// one (a replay).
///
/// The engine reports timings in batches, about every 100 ms in profile
/// mode, so frames arrive a little after they are drawn.
class FrameFeed {
  FrameFeed({required this.screenAt, this.onBatch});

  final String? Function(int vsyncMicros) screenAt;
  final void Function(List<FrameRecord> batch)? onBatch;

  final List<FrameWindow> _windows = [];
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    final batch = [
      for (final t in timings)
        FrameRecord.fromTiming(
          t,
          screenAt(t.timestampInMicroseconds(FramePhase.vsyncStart)),
        ),
    ];
    add(batch);
  }

  /// Entry point for frames (also used by tests).
  void add(List<FrameRecord> batch) {
    for (final w in List.of(_windows)) {
      w._take(batch);
    }
    onBatch?.call(batch);
  }

  /// Collects every frame that starts after [afterMicros].
  FrameWindow open(int afterMicros) {
    final w = FrameWindow._(afterMicros, this);
    _windows.add(w);
    return w;
  }
}

class FrameWindow {
  FrameWindow._(this.afterMicros, this._feed);

  final int afterMicros;
  final FrameFeed _feed;
  final List<FrameRecord> _frames = [];
  int? _untilMicros;
  Completer<void>? _complete;

  void _take(List<FrameRecord> batch) {
    for (final f in batch) {
      if (f.startMicros <= afterMicros) continue;
      final until = _untilMicros;
      if (until != null && f.startMicros > until) {
        _complete?.complete();
        _complete = null;
        continue;
      }
      _frames.add(f);
      if (until != null && f.startMicros == until) {
        _complete?.complete();
        _complete = null;
      }
    }
  }

  /// Stops collecting frames. Safe to call more than once, and after
  /// [close].
  void cancel() {
    _feed._windows.remove(this);
    _complete?.complete();
    _complete = null;
  }

  /// Ends the window at the frame starting at [untilMicros] and waits for
  /// that frame's timing to arrive (at most [timeout]).
  Future<List<FrameRecord>> close(
    int untilMicros, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    _untilMicros = untilMicros;
    final arrived = _frames.any((f) => f.startMicros >= untilMicros);
    if (!arrived) {
      _complete = Completer<void>();
      await _complete!.future.timeout(timeout, onTimeout: () {});
    }
    cancel();
    return [
      for (final f in _frames)
        if (f.startMicros <= untilMicros) f,
    ];
  }
}

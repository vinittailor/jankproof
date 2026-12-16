import 'dart:async';
import 'dart:ui' show Offset, Size;

import 'package:flutter/gestures.dart';

/// Kinds of input a recording holds: touch or mouse drags (and drags the
/// system cancelled), trackpad two-finger scrolls, and mouse-wheel ticks.
enum InputType { down, move, up, cancel, panStart, panUpdate, panEnd, scroll }

/// One input event, timed from the start of the recording.
class RecordedInput {
  const RecordedInput(
    this.type,
    this.time,
    this.position,
    this.gesture, [
    this.extra = Offset.zero,
  ]);

  factory RecordedInput.fromJson(Map<String, Object?> j) => RecordedInput(
    InputType.values.byName(j['type']! as String),
    Duration(microseconds: (j['t']! as num).toInt()),
    Offset((j['x']! as num).toDouble(), (j['y']! as num).toDouble()),
    (j['g']! as num).toInt(),
    Offset(
      ((j['ex'] ?? 0) as num).toDouble(),
      ((j['ey'] ?? 0) as num).toDouble(),
    ),
  );

  final InputType type;
  final Duration time;

  /// In logical pixels.
  final Offset position;

  /// Which gesture the event belongs to; -1 for wheel ticks.
  final int gesture;

  /// Total pan for trackpad updates, scroll delta for wheel ticks.
  final Offset extra;

  bool get startsGesture =>
      type == InputType.down ||
      type == InputType.panStart ||
      type == InputType.scroll;
  bool get endsGesture =>
      type == InputType.up ||
      type == InputType.cancel ||
      type == InputType.panEnd;

  Map<String, Object> toJson() => {
    'type': type.name,
    't': time.inMicroseconds,
    'x': position.dx,
    'y': position.dy,
    'g': gesture,
    if (extra != Offset.zero) 'ex': extra.dx,
    if (extra != Offset.zero) 'ey': extra.dy,
  };
}

/// A recorded scenario: the input, how long it lasted, the window it was
/// made in, and the screen changes it caused (for the replay check).
class Recording {
  const Recording({
    required this.inputs,
    required this.duration,
    required this.windowSize,
    required this.screensOpened,
    required this.pops,
  });

  factory Recording.fromJson(Map<String, Object?> j) {
    if (j['version'] != formatVersion) {
      throw FormatException(
        'This recording was made by a different JankProof version '
        '(format ${j['version']}, expected $formatVersion). Record it again.',
      );
    }
    final size = j['window']! as Map<String, Object?>;
    return Recording(
      inputs: [
        for (final e in j['inputs']! as List<Object?>)
          RecordedInput.fromJson(e! as Map<String, Object?>),
      ],
      duration: Duration(microseconds: (j['durationUs']! as num).toInt()),
      windowSize: Size(
        (size['w']! as num).toDouble(),
        (size['h']! as num).toDouble(),
      ),
      screensOpened: [
        for (final s in j['screensOpened']! as List<Object?>) s! as String,
      ],
      pops: (j['pops']! as num).toInt(),
    );
  }

  static const formatVersion = 1;

  final List<RecordedInput> inputs;
  final Duration duration;

  /// Logical size of the app window. Replays need the same size, or
  /// touches land on different widgets.
  final Size windowSize;

  final List<String> screensOpened;
  final int pops;

  Map<String, Object> toJson() => {
    'version': formatVersion,
    'inputs': [for (final e in inputs) e.toJson()],
    'durationUs': duration.inMicroseconds,
    'window': {'w': windowSize.width, 'h': windowSize.height},
    'screensOpened': screensOpened,
    'pops': pops,
  };
}

/// Records real input as the user interacts with the app.
class InputRecorder {
  InputRecorder({this.maxInputs = defaultMaxInputs});

  /// About ten minutes of continuous dragging at 30 events a second. Prove
  /// recordings should be 5 to 20 seconds long.
  static const defaultMaxInputs = 20000;

  /// Input events kept at most; later ones are dropped and [truncated]
  /// becomes true.
  final int maxInputs;

  /// True when the recording hit [maxInputs] and stopped keeping input.
  bool get truncated => _truncated;
  bool _truncated = false;

  final _inputs = <RecordedInput>[];
  final _gestureByPointer = <int, int>{};

  /// Every event type seen, recorded or not, to explain an empty recording.
  final seenTypes = <String, int>{};

  Duration? _start;
  int _nextGesture = 0;
  bool _active = false;
  final Stopwatch _clock = Stopwatch();
  Duration? _firstAt;

  bool get isRecording => _active;

  /// Time from the first recorded input until now: the recording's length.
  Duration get activeDuration =>
      _firstAt == null ? Duration.zero : _clock.elapsed - _firstAt!;

  void start() {
    _inputs.clear();
    _gestureByPointer.clear();
    seenTypes.clear();
    _start = null;
    _nextGesture = 0;
    _firstAt = null;
    _truncated = false;
    _clock
      ..reset()
      ..start();
    _active = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onEvent);
  }

  List<RecordedInput> stop() {
    if (_active) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onEvent);
    }
    _gestureByPointer.clear();
    _active = false;
    return List.of(_inputs);
  }

  void _onEvent(PointerEvent e) {
    final name = '${e.runtimeType}/${e.kind.name}';
    seenTypes[name] = (seenTypes[name] ?? 0) + 1;
    if (e.synthesized || e.device >= Replayer.firstReplayDevice) return;
    final type = switch (e) {
      PointerDownEvent() => InputType.down,
      PointerMoveEvent() => InputType.move,
      PointerUpEvent() => InputType.up,
      PointerCancelEvent() => InputType.cancel,
      PointerPanZoomStartEvent() => InputType.panStart,
      PointerPanZoomUpdateEvent() => InputType.panUpdate,
      PointerPanZoomEndEvent() => InputType.panEnd,
      PointerScrollEvent() => InputType.scroll,
      _ => null,
    };
    if (type == null) return;
    if (_inputs.length >= maxInputs) {
      _truncated = true;
      return;
    }
    _start ??= e.timeStamp;
    _firstAt ??= _clock.elapsed;
    final t = e.timeStamp - _start!;
    if (e is PointerScrollEvent) {
      _inputs.add(RecordedInput(type, t, e.position, -1, e.scrollDelta));
      return;
    }
    if (type == InputType.down || type == InputType.panStart) {
      _gestureByPointer[e.pointer] = _nextGesture++;
    }
    final gesture = _gestureByPointer[e.pointer];
    if (gesture == null) return; // began before recording started
    final extra = e is PointerPanZoomUpdateEvent ? e.pan : Offset.zero;
    _inputs.add(RecordedInput(type, t, e.position, gesture, extra));
    if (type == InputType.up ||
        type == InputType.cancel ||
        type == InputType.panEnd) {
      _gestureByPointer.remove(e.pointer);
    }
  }
}

/// What a replay did besides drawing frames.
class ReplayStats {
  ReplayStats({
    required this.waited,
    required this.touchesBeforeReady,
    required this.maxLatenessMs,
  });

  /// Time spent waiting for the app to finish loading.
  final Duration waited;

  /// Gestures that started while the app was still loading (waiting timed
  /// out, or waiting was off).
  final int touchesBeforeReady;

  /// Worst delay between when an event was due and when it was sent.
  final double maxLatenessMs;
}

/// Plays a recording back through Flutter's input handling, keeping the
/// original timing within each gesture so fling speed is identical on every
/// replay. Drags replay as touch, trackpad pans as trackpad, wheel ticks as
/// mouse.
class Replayer {
  /// Device ids for replayed input; the recorder ignores them.
  static const firstReplayDevice = 0x7A4E0000;
  static const _touchDevice = firstReplayDevice;
  static const _trackpadDevice = firstReplayDevice + 1;
  static const _mouseDevice = firstReplayDevice + 2;

  static final Stopwatch _clock = Stopwatch()..start();
  static int _nextPointer = 0x7A4E0000;

  /// Before each gesture, [waitUntilReady] is awaited and the rest of the
  /// recording moves later by however long it took. [isBusy] tells whether
  /// a gesture still started during loading.
  Future<ReplayStats> play(
    Recording recording, {
    Future<Duration> Function()? waitUntilReady,
    bool Function()? isBusy,
  }) async {
    var shift = Duration.zero;
    var touchesBeforeReady = 0;
    var maxLatenessMs = 0.0;
    final sw = Stopwatch()..start();
    final base = _clock.elapsed;
    final ids = <int, int>{};
    final last = <int, Offset>{};
    final lastPan = <int, Offset>{};
    // Gestures pressed down and not yet lifted, with the kind that started
    // them, so none is left down if the recording (or the replay) stops
    // halfway through one.
    final open = <int, InputType>{};

    try {
      for (final e in recording.inputs) {
        final due = e.time + shift - sw.elapsed;
        if (due > Duration.zero) await Future<void>.delayed(due);
        if (e.startsGesture) {
          if (waitUntilReady != null) shift += await waitUntilReady();
          if (isBusy?.call() ?? false) touchesBeforeReady++;
        }
        final late = (sw.elapsed - e.time - shift).inMicroseconds / 1000;
        if (late > maxLatenessMs) maxLatenessMs = late;
        final id = ids.putIfAbsent(e.gesture, () => _nextPointer++);
        final ts = base + e.time + shift;
        final PointerEvent event = switch (e.type) {
          InputType.down => PointerDownEvent(
            timeStamp: ts,
            pointer: id,
            kind: PointerDeviceKind.touch,
            device: _touchDevice,
            position: e.position,
          ),
          InputType.move => PointerMoveEvent(
            timeStamp: ts,
            pointer: id,
            kind: PointerDeviceKind.touch,
            device: _touchDevice,
            position: e.position,
            delta: e.position - (last[e.gesture] ?? e.position),
          ),
          InputType.up => PointerUpEvent(
            timeStamp: ts,
            pointer: id,
            kind: PointerDeviceKind.touch,
            device: _touchDevice,
            position: e.position,
          ),
          InputType.cancel => PointerCancelEvent(
            timeStamp: ts,
            pointer: id,
            kind: PointerDeviceKind.touch,
            device: _touchDevice,
            position: e.position,
          ),
          InputType.panStart => PointerPanZoomStartEvent(
            timeStamp: ts,
            pointer: id,
            device: _trackpadDevice,
            position: e.position,
          ),
          InputType.panUpdate => PointerPanZoomUpdateEvent(
            timeStamp: ts,
            pointer: id,
            device: _trackpadDevice,
            position: e.position,
            pan: e.extra,
            panDelta: e.extra - (lastPan[e.gesture] ?? Offset.zero),
          ),
          InputType.panEnd => PointerPanZoomEndEvent(
            timeStamp: ts,
            pointer: id,
            device: _trackpadDevice,
            position: e.position,
          ),
          InputType.scroll => PointerScrollEvent(
            timeStamp: ts,
            kind: PointerDeviceKind.mouse,
            device: _mouseDevice,
            position: e.position,
            scrollDelta: e.extra,
          ),
        };
        last[e.gesture] = e.position;
        if (e.type == InputType.panUpdate) lastPan[e.gesture] = e.extra;
        if (e.type == InputType.down || e.type == InputType.panStart) {
          open[e.gesture] = e.type;
        }
        GestureBinding.instance.handlePointerEvent(event);
        if (e.endsGesture) {
          ids.remove(e.gesture);
          last.remove(e.gesture);
          lastPan.remove(e.gesture);
          open.remove(e.gesture);
        }
      }
      // Let the tail of the recording (a fling settling) play out too.
      final rest = recording.duration + shift - sw.elapsed;
      if (rest > Duration.zero) await Future<void>.delayed(rest);
    } finally {
      _release(open, ids, last, base + recording.duration + shift);
    }
    return ReplayStats(
      waited: shift,
      touchesBeforeReady: touchesBeforeReady,
      maxLatenessMs: maxLatenessMs,
    );
  }

  /// Lifts every gesture still down: a cancelled touch, an ended trackpad
  /// pan. Without this a pointer would stay pressed in the app.
  static void _release(
    Map<int, InputType> open,
    Map<int, int> ids,
    Map<int, Offset> last,
    Duration ts,
  ) {
    for (final MapEntry(key: gesture, value: type) in open.entries) {
      final id = ids[gesture];
      if (id == null) continue;
      final position = last[gesture] ?? Offset.zero;
      GestureBinding.instance.handlePointerEvent(
        type == InputType.panStart
            ? PointerPanZoomEndEvent(
                timeStamp: ts,
                pointer: id,
                device: _trackpadDevice,
                position: position,
              )
            : PointerCancelEvent(
                timeStamp: ts,
                pointer: id,
                kind: PointerDeviceKind.touch,
                device: _touchDevice,
                position: position,
              ),
      );
    }
    open.clear();
  }
}

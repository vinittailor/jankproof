import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'frames.dart';
import 'input.dart';
import 'leaks.dart';
import 'platform_stub.dart' if (dart.library.io) 'platform_io.dart' as platform;
import 'protocol.dart';
import 'readiness.dart';
import 'routes.dart';
import 'scope.dart';

/// A request the app can't carry out, with a plain-English reason for the
/// DevTools tab to show.
class JankProofRefusal implements Exception {
  JankProofRefusal(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Everything JankProof runs inside the app. Never created in release
/// builds: the public API checks `kReleaseMode` first, so this code is
/// removed from them.
class JankProofRuntime {
  JankProofRuntime() {
    routes = RouteTracker(onEvent: _onRoute);
    frames = FrameFeed(screenAt: routes.screenAt, onBatch: _postFrames);
    leaks = LeakWatcher(
      currentScreen: () => routes.currentRoute,
      onLeaks: (screen, objects) => developer.postEvent(JankProofEvents.leaks, {
        'route': screen,
        'objects': objects,
      }),
    );
  }

  static JankProofRuntime? _instance;
  static JankProofRuntime get instance => _instance ??= JankProofRuntime();

  late final RouteTracker routes;
  late final FrameFeed frames;
  late final LeakWatcher leaks;
  late final readiness = Readiness(onChange: _onLoadingChange);

  /// While a replay runs: frame-clock spans in which the app was loading,
  /// as (start, end); end is null while still loading.
  List<(int, int?)>? _loadingSpans;

  void _onLoadingChange(bool loading) {
    final spans = _loadingSpans;
    if (spans == null) return;
    final now =
        SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
    if (loading) {
      spans.add((now, null));
    } else if (spans.isNotEmpty && spans.last.$2 == null) {
      spans[spans.length - 1] = (spans.last.$1, now);
    }
  }

  final recorder = InputRecorder();
  final replayer = Replayer();

  /// The A/B switch: true while Prove runs an "after" replay.
  bool isAfter = false;

  /// How often the app read [isAfter]. If it never does during a replay,
  /// "before" and "after" ran the same code, and Prove says so.
  int isAfterReads = 0;

  /// Whether HTTP tracking was installed. [info] also checks it's still
  /// in place (the app may have replaced `HttpOverrides.global` since).
  bool httpTracking = false;
  bool? isEmulator;
  Future<void>? _emulatorCheck;

  /// Whether live frames are posted to DevTools (off in tests).
  bool postFrames = true;

  String? _operation;
  int _recordLogStart = 0;
  bool _started = false;

  void start({required bool trackHttp}) {
    if (_started) return;
    _started = true;
    frames.start();
    leaks.start();
    if (trackHttp) httpTracking = platform.installHttpTracking(readiness.begin);
    _emulatorCheck = platform.detectEmulator().then((v) => isEmulator = v);
    _register(JankProofExtensions.info, (_) async {
      // The check is quick, but may not be done when the tab first asks.
      await _emulatorCheck?.timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
      return info();
    });
    _register(JankProofExtensions.recordStart, (_) => recordStart());
    _register(JankProofExtensions.recordStop, (_) async => recordStop());
    _register(
      JankProofExtensions.replay,
      (p) => replay(p['recording'] ?? '', side: p['side'] ?? 'none'),
    );
    _register(
      JankProofExtensions.leaks,
      (_) async => {'supported': LeakWatcher.supported, 'leaks': leaks.reports},
    );
  }

  void _register(
    String name,
    Future<Map<String, Object?>> Function(Map<String, String> params) handler,
  ) {
    developer.registerExtension(name, (method, params) async {
      try {
        final result = await handler(params);
        return developer.ServiceExtensionResponse.result(
          jsonEncode({'ok': true, ...result}),
        );
      } on JankProofRefusal catch (e) {
        return _failure(e.code, e.message);
      } catch (e) {
        return _failure('internal', 'JankProof hit an error in the app: $e');
      }
    });
  }

  static developer.ServiceExtensionResponse _failure(String code, String msg) =>
      developer.ServiceExtensionResponse.result(
        jsonEncode({'ok': false, 'error': code, 'message': msg}),
      );

  void _onRoute(RouteEvent e) {
    developer.postEvent(JankProofEvents.route, e.toJson());
    final route = e.routeObject;
    if (e.isScreen && route != null && (e.op == 'pop' || e.op == 'remove')) {
      leaks.screenClosed(route, e.route);
    }
    // pushReplacement and friends report only didReplace, never a pop or
    // remove for the screen they close.
    final replaced = e.replacedObject;
    if (e.op == 'replace' &&
        replaced != null &&
        RouteTracker.isScreen(replaced)) {
      leaks.screenClosed(replaced, RouteTracker.nameOf(replaced));
    }
  }

  void _postFrames(List<FrameRecord> batch) {
    if (!postFrames || batch.isEmpty) return;
    developer.postEvent(JankProofEvents.frames, {
      'frames': [for (final f in batch) f.toJson()],
    });
  }

  Map<String, Object?> info() => {
    'protocol': jankProofProtocolVersion,
    'buildMode': kDebugMode
        ? 'debug'
        : kProfileMode
        ? 'profile'
        : 'release',
    'isEmulator': isEmulator,
    'canReset': JankProofScope.current != null,
    'screen': routes.current,
    'operation': _operation,
    'loading': readiness.pending,
    'httpTracking': httpTracking && platform.httpTrackingActive(),
    'leakTracking': LeakWatcher.supported,
    'isAfter': isAfter,
    'window': _sizeJson(windowSize()),
    'topInset': topInset(),
    'refreshHz': refreshRate(),
  };

  static double refreshRate() {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final view = dispatcher.implicitView ?? dispatcher.views.first;
    final hz = view.display.refreshRate;
    return hz > 0 ? hz : 60;
  }

  /// Height of the status bar (or notch) in logical pixels: on phones the
  /// app bar starts below it.
  static double topInset() {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final view = dispatcher.implicitView ?? dispatcher.views.first;
    return view.viewPadding.top / view.devicePixelRatio;
  }

  static Size windowSize() {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final view = dispatcher.implicitView ?? dispatcher.views.first;
    return view.physicalSize / view.devicePixelRatio;
  }

  static Map<String, double> _sizeJson(Size s) => {'w': s.width, 'h': s.height};

  Future<void> _resetApp() async {
    final scope = JankProofScope.current;
    if (scope == null) return;
    leaks.forget(routes.resetStacks());
    await scope.restart();
  }

  void _begin(String operation) {
    final running = _operation;
    if (running != null) {
      throw JankProofRefusal(
        'busy',
        'JankProof is already $running. Wait for it to finish.',
      );
    }
    _operation = operation;
  }

  /// Starts recording. A recording already running (the tab was reloaded
  /// while it ran, for example) is thrown away and recording starts again.
  Future<Map<String, Object?>> recordStart() async {
    if (_operation == 'recording') {
      recorder.stop();
      routes.hold(null);
      _operation = null;
    }
    _begin('recording');
    isAfter = false;
    try {
      await _resetApp();
      await readiness.waitUntilReady();
      _recordLogStart = routes.mark();
      routes.hold(_recordLogStart);
      recorder.start();
      return {'canReset': JankProofScope.current != null};
    } catch (_) {
      _operation = null;
      rethrow;
    }
  }

  Map<String, Object?> recordStop() {
    if (!recorder.isRecording) {
      throw JankProofRefusal('notRecording', 'Recording has not started.');
    }
    final duration = recorder.activeDuration;
    final inputs = recorder.stop();
    _operation = null;
    final log = routes.since(_recordLogStart);
    routes.hold(null);
    if (recorder.truncated) {
      throw JankProofRefusal(
        'tooLong',
        'The recording reached ${recorder.maxInputs} input events, the most '
            'JankProof keeps, so it was stopped there. Record a shorter '
            'scenario: 5 to 20 seconds is enough.',
      );
    }
    if (inputs.isEmpty) {
      throw JankProofRefusal(
        'empty',
        'Nothing was recorded. Between Record and Stop, scroll, drag or tap '
            'inside the app window. (Input seen: '
            '${recorder.seenTypes.isEmpty ? 'none' : recorder.seenTypes.keys.join(', ')}.)',
      );
    }
    final recording = Recording(
      inputs: inputs,
      duration: duration,
      windowSize: windowSize(),
      screensOpened: _opened(log),
      pops: _pops(log),
    );
    return {'recording': recording.toJson()};
  }

  static List<String> _opened(List<RouteEvent> log) => [
    for (final e in log)
      if (e.op == 'push' || e.op == 'replace') e.route,
  ];

  static int _pops(List<RouteEvent> log) =>
      log.where((e) => e.op == 'pop').length;

  /// Replays [recordingJson] once from a fresh app and returns its frames
  /// and trace. [side] is `before`, `after` or `none`.
  Future<Map<String, Object?>> replay(
    String recordingJson, {
    String side = 'none',
  }) async {
    final Recording recording;
    try {
      recording = Recording.fromJson(
        jsonDecode(recordingJson) as Map<String, Object?>,
      );
    } on FormatException catch (e) {
      throw JankProofRefusal('badRecording', e.message);
    } catch (e) {
      throw JankProofRefusal('badRecording', 'The recording is damaged: $e');
    }
    final size = windowSize();
    final want = recording.windowSize;
    if ((size.width - want.width).abs() > 1 ||
        (size.height - want.height).abs() > 1) {
      throw JankProofRefusal(
        'windowSize',
        'The recording was made in a ${_wh(want)} window but the app is now '
            '${_wh(size)}, so touches would land on different things. Use '
            'the same device and orientation, or resize the window.',
      );
    }
    if (!const {'before', 'after', 'none'}.contains(side)) {
      throw JankProofRefusal('badSide', 'Unknown side "$side".');
    }

    _begin('replaying');
    try {
      isAfter = side == 'after';
      final readsBefore = isAfterReads;
      await _resetApp();
      await readiness.waitUntilReady();
      final binding = SchedulerBinding.instance;
      await binding.endOfFrame;
      final window = frames.open(
        binding.currentSystemFrameTimeStamp.inMicroseconds,
      );
      final logStart = routes.mark();
      routes.hold(logStart);
      // Frames drawn while the app is loading (spinners, placeholders)
      // say nothing about its code, and how many there are depends on how
      // long loading took, so they're left out. Found on the example app
      // 2026-12-06: random loading times made an unchanged screen look 25%
      // slower or faster.
      final spans = _loadingSpans = [];
      final sw = Stopwatch()..start();
      final ReplayStats stats;
      final List<FrameRecord> list;
      final Duration duration;
      try {
        try {
          stats = await replayer.play(
            recording,
            waitUntilReady: readiness.waitUntilReady,
            isBusy: () => readiness.isBusy,
          );
        } finally {
          _loadingSpans = null;
        }
        duration = sw.elapsed;
        await binding.endOfFrame;
        list = await window.close(
          binding.currentSystemFrameTimeStamp.inMicroseconds,
        );
      } finally {
        // A replay that failed must not keep collecting frames forever.
        window.cancel();
      }
      final log = routes.since(logStart);
      bool whileLoading(FrameRecord f) => spans.any(
        (s) => f.startMicros > s.$1 && (s.$2 == null || f.startMicros <= s.$2!),
      );
      final measured = list.where((f) => !whileLoading(f)).toList();
      return {
        'side': side,
        'reset': JankProofScope.current != null,
        'trace': {
          'screensOpened': _opened(log),
          'durationMs': duration.inMicroseconds / 1000,
          'waitedMs': stats.waited.inMicroseconds / 1000,
          'touchesBeforeReady': stats.touchesBeforeReady,
          'backFailures': math.max(0, recording.pops - _pops(log)),
          'framesWhileLoading': list.length - measured.length,
        },
        'maxLatenessMs': stats.maxLatenessMs,
        'isAfterReads': isAfterReads - readsBefore,
        'frames': [for (final f in measured) f.toJson()],
      };
    } finally {
      _operation = null;
      isAfter = false;
      routes.hold(null);
    }
  }

  static String _wh(Size s) => '${s.width.round()}x${s.height.round()}';
}

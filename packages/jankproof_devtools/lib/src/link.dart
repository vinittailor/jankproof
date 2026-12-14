import 'dart:async';
import 'dart:convert';

import 'package:jankproof_engine/jankproof_engine.dart';
import 'package:vm_service/vm_service.dart';

/// Protocol version this tab speaks (see the app package's protocol.dart).
const supportedProtocol = 1;

/// What the connected app is and what it supports.
class AppInfo {
  const AppInfo({
    required this.deepMode,
    required this.buildMode,
    required this.refreshHz,
    this.isEmulator,
    this.canReset = false,
    this.leakTracking = false,
    this.protocol,
    this.screen,
  });

  factory AppInfo.fromJson(Map<String, Object?> j) => AppInfo(
    deepMode: true,
    buildMode: BuildMode.values.byName(j['buildMode']! as String),
    refreshHz: (j['refreshHz'] as num?)?.toDouble() ?? 60,
    isEmulator: j['isEmulator'] as bool?,
    canReset: j['canReset'] as bool? ?? false,
    leakTracking: j['leakTracking'] as bool? ?? false,
    protocol: (j['protocol'] as num?)?.toInt(),
    screen: j['screen'] as String?,
  );

  /// True when the app calls the JankProof API (`JankProof.wrap` or
  /// `observer`): screen names, recording and Prove work. False in
  /// zero-config mode (only the dev dependency): frames only.
  final bool deepMode;
  final BuildMode buildMode;
  final double refreshHz;
  final bool? isEmulator;
  final bool canReset;
  final bool leakTracking;
  final int? protocol;
  final String? screen;

  FrameBudget get budget => FrameBudget.fromRefreshRate(refreshHz);

  bool get protocolMismatch =>
      deepMode && protocol != null && protocol != supportedProtocol;
}

/// A recording made in the app, kept as the app sent it (it's sent back
/// unchanged for each replay).
class AppRecording {
  AppRecording(this.json);

  final Map<String, Object?> json;

  String get encoded => jsonEncode(json);
  int get inputCount => (json['inputs']! as List<Object?>).length;
  Duration get duration =>
      Duration(microseconds: (json['durationUs']! as num).toInt());
  List<String> get screensOpened => [
    for (final s in json['screensOpened']! as List<Object?>) s! as String,
  ];

  /// What the replays are checked against.
  ReplayTrace get trace => ReplayTrace(
    screensOpened: screensOpened,
    durationMs: duration.inMicroseconds / 1000,
  );
}

/// One replay's result.
class AppReplay {
  AppReplay(this.side, this.frames, this.trace, this.isAfterReads);

  factory AppReplay.fromJson(Map<String, Object?> j) {
    final t = j['trace']! as Map<String, Object?>;
    return AppReplay(
      j['side']! as String,
      [
        for (final f in j['frames']! as List<Object?>)
          FrameSample.fromJson(f! as Map<String, Object?>),
      ],
      ReplayTrace(
        screensOpened: [
          for (final s in t['screensOpened']! as List<Object?>) s! as String,
        ],
        durationMs: (t['durationMs']! as num).toDouble(),
        waitedMs: (t['waitedMs']! as num).toDouble(),
        touchesBeforeReady: (t['touchesBeforeReady']! as num).toInt(),
        backFailures: (t['backFailures']! as num).toInt(),
      ),
      (j['isAfterReads'] as num?)?.toInt() ?? 0,
    );
  }

  final String side;
  final List<FrameSample> frames;
  final ReplayTrace trace;

  /// How often the app read `JankProof.isAfter` during this replay.
  final int isAfterReads;

  ReplayFrames get replayFrames => ReplayFrames(frames: frames, trace: trace);
}

/// The app refused a request; [message] is plain English for the user.
class LinkFailure implements Exception {
  LinkFailure(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Everything the tab needs from the running app. [VmAppLink] is the real
/// one; tests use a fake.
abstract class AppLink {
  Future<AppInfo> info();

  /// Frames as they're drawn (batches).
  Stream<List<FrameSample>> get frames;

  /// Screen changes (app side only).
  Stream<RouteChange> get screenOpened;

  /// Leak reports: screen and its undisposed objects (Debug only).
  Stream<(String, Map<String, int>)> get leaks;

  Future<void> recordStart();
  Future<AppRecording> recordStop();
  Future<AppReplay> replay(AppRecording recording, {required String side});

  /// Which functions ran on the UI thread while [frame] was built, from
  /// the VM's CPU samples. Empty when the VM no longer has samples for it.
  Future<FrameCode> frameCode(FrameSample frame);

  void dispose();
}

/// Talks to the app over the VM service.
class VmAppLink implements AppLink {
  VmAppLink(this.service, this.isolateId);

  final VmService service;
  final String isolateId;

  final _frames = StreamController<List<FrameSample>>.broadcast();
  final _screens = StreamController<RouteChange>.broadcast();
  final _leaks = StreamController<(String, Map<String, int>)>.broadcast();
  StreamSubscription<Event>? _sub;

  /// Set once app-side frames arrive; Flutter's own frame events are then
  /// ignored so frames aren't counted twice.
  bool _appFrames = false;

  @override
  Stream<List<FrameSample>> get frames => _frames.stream;
  @override
  Stream<RouteChange> get screenOpened => _screens.stream;
  @override
  Stream<(String, Map<String, int>)> get leaks => _leaks.stream;

  Future<void> start() async {
    _sub = service.onExtensionEvent.listen(_onEvent);
    try {
      await service.streamListen(EventStreams.kExtension);
    } on RPCError catch (e) {
      // 103: DevTools is already listening to this stream, which is fine.
      if (e.code != 103) rethrow;
    }
  }

  void _onEvent(Event e) {
    if (e.isolate?.id != isolateId) return;
    final data = e.extensionData?.data ?? const <String, Object?>{};
    switch (e.extensionKind) {
      case 'jankproof.frames':
        _appFrames = true;
        _frames.add([
          for (final f in data['frames']! as List<Object?>)
            FrameSample.fromJson(f! as Map<String, Object?>),
        ]);
      case 'Flutter.Frame' when !_appFrames:
        // Zero-config mode: Flutter's own frame event, times in µs.
        _frames.add([
          FrameSample(
            startMicros: (data['startTime']! as num).toInt(),
            uiMs: (data['build']! as num) / 1000,
            rasterMs: (data['raster']! as num) / 1000,
          ),
        ]);
      case 'jankproof.route':
        final op = data['op'];
        if (op == 'push' || op == 'replace') {
          _screens.add(
            RouteChange(
              atMicros: (data['at']! as num).toInt(),
              route: data['route']! as String,
            ),
          );
        }
      case 'jankproof.leaks':
        _leaks.add((
          data['route']! as String,
          {
            for (final MapEntry(:key, :value)
                in (data['objects']! as Map<String, Object?>).entries)
              key: (value! as num).toInt(),
          },
        ));
    }
  }

  Future<Map<String, Object?>> _call(
    String method, [
    Map<String, String> args = const {},
  ]) async {
    final response = await service.callServiceExtension(
      method,
      isolateId: isolateId,
      args: args,
    );
    final json = response.json ?? const <String, Object?>{};
    if (json['ok'] != true) {
      throw LinkFailure(
        json['error'] as String? ?? 'unknown',
        json['message'] as String? ?? 'The app refused the request.',
      );
    }
    return json;
  }

  @override
  Future<AppInfo> info() async {
    try {
      return AppInfo.fromJson(await _call('ext.jankproof.info'));
    } on RPCError catch (e) {
      // -32601: the app doesn't call the JankProof API (zero-config mode).
      if (e.code != -32601) rethrow;
    }
    final isolate = await service.getIsolate(isolateId);
    final debug =
        isolate.extensionRPCs?.contains('ext.flutter.debugPaint') ?? false;
    return AppInfo(
      deepMode: false,
      buildMode: debug ? BuildMode.debug : BuildMode.profile,
      refreshHz: await _flutterRefreshRate() ?? 60,
    );
  }

  /// The refresh rate Flutter reports, the way DevTools asks for it.
  Future<double?> _flutterRefreshRate() async {
    try {
      final views = await service.callMethod(
        '_flutter.listViews',
        args: {'isolateId': isolateId},
      );
      final list = views.json?['views'] as List<Object?>?;
      final viewId = (list?.firstOrNull as Map<String, Object?>?)?['id'];
      if (viewId == null) return null;
      final r = await service.callMethod(
        '_flutter.getDisplayRefreshRate',
        args: {'viewId': viewId},
      );
      return (r.json?['fps'] as num?)?.toDouble();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> recordStart() => _call('ext.jankproof.recordStart');

  @override
  Future<AppRecording> recordStop() async {
    final json = await _call('ext.jankproof.recordStop');
    return AppRecording(json['recording']! as Map<String, Object?>);
  }

  @override
  Future<AppReplay> replay(
    AppRecording recording, {
    required String side,
  }) async => AppReplay.fromJson(
    await _call('ext.jankproof.replay', {
      'recording': recording.encoded,
      'side': side,
    }),
  );

  String? _appPackage;

  @override
  Future<FrameCode> frameCode(FrameSample frame) async {
    _appPackage ??= await _rootPackage();
    // Build starts right after vsync; allow 1.5 ms for the gap and for
    // the sample that lands on the edge.
    final samples = await service.getCpuSamples(
      isolateId,
      frame.startMicros,
      (frame.uiMs * 1000).round() + 1500,
    );
    final fns = samples.functions ?? const <ProfileFunction>[];
    final converted = List<CodeFrame?>.filled(fns.length, null);
    CodeFrame at(int i) => converted[i] ??= _codeFrame(fns[i]);
    return attributeCpu([
      for (final s in samples.samples ?? const <CpuSample>[])
        [for (final i in s.stack ?? const <int>[]) at(i)],
    ], appPackage: _appPackage);
  }

  /// `my_app` from the main library `package:my_app/main.dart`.
  Future<String?> _rootPackage() async {
    final uri = (await service.getIsolate(isolateId)).rootLib?.uri ?? '';
    final m = RegExp('^package:([^/]+)/').firstMatch(uri);
    return m?.group(1);
  }

  static CodeFrame _codeFrame(ProfileFunction pf) {
    final fn = pf.function;
    if (fn is FuncRef) {
      return CodeFrame(
        name: _qualifiedName(fn),
        library: _libraryOf(fn) ?? '',
        file: pf.resolvedUrl,
        line: fn.location?.line,
      );
    }
    final name = fn is NativeFunction ? fn.name : '$fn';
    return CodeFrame(name: name ?? '?', library: 'native');
  }

  static String _qualifiedName(FuncRef fn) {
    final parts = <String>[_shortName(fn.name ?? '?')];
    Object? owner = fn.owner;
    while (owner != null) {
      if (owner is FuncRef) {
        parts.add(_shortName(owner.name ?? '?'));
        owner = owner.owner;
      } else if (owner is ClassRef) {
        parts.add(owner.name ?? '?');
        owner = null;
      } else {
        owner = null;
      }
    }
    return parts.reversed.join('.');
  }

  static String _shortName(String name) =>
      name == '<anonymous closure>' ? '<closure>' : name;

  static String? _libraryOf(Object? owner) {
    if (owner is LibraryRef) return owner.uri;
    if (owner is ClassRef) return owner.library?.uri;
    if (owner is FuncRef) return _libraryOf(owner.owner);
    return null;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _frames.close();
    _screens.close();
    _leaks.close();
  }
}

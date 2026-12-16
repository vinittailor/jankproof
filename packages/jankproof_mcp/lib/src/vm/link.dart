import 'dart:async';
import 'dart:convert';

import '../../engine.dart';
import 'package:vm_service/vm_service.dart';

/// Protocol version this package speaks to the app (see `protocol.dart` in
/// package:jankproof). The DevTools tab and the MCP server both use it.
const supportedProtocol = 1;

/// What the connected app is and what it supports.
class AppInfo {
  /// App facts; normally from [AppLink.info].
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

  /// Reads the answer of the app's `ext.jankproof.info` extension.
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

  /// How the app was built.
  final BuildMode buildMode;

  /// The refresh rate Flutter reports for the display.
  final double refreshHz;

  /// Whether the app runs in an emulator or simulator; null when unknown.
  final bool? isEmulator;

  /// Whether the app can go back to its first screen before a recording.
  final bool canReset;

  /// Whether the app reports undisposed objects (Debug mode only).
  final bool leakTracking;

  /// The protocol version the app speaks; null in zero-config mode.
  final int? protocol;

  /// The screen open now, if known.
  final String? screen;

  /// The frame budget for [refreshHz].
  FrameBudget get budget => FrameBudget.fromRefreshRate(refreshHz);

  /// True when the app's package:jankproof speaks a different protocol
  /// version than this package ([supportedProtocol]).
  bool get protocolMismatch =>
      deepMode && protocol != null && protocol != supportedProtocol;
}

/// A recording made in the app, kept as the app sent it (it's sent back
/// unchanged for each replay).
class AppRecording {
  /// Wraps the JSON the app sent.
  AppRecording(this.json);

  /// The recording as the app sent it.
  final Map<String, Object?> json;

  /// [json] as a string, the form the app's replay extension takes.
  String get encoded => jsonEncode(json);

  /// How many inputs (touches, scrolls) were recorded.
  int get inputCount => (json['inputs']! as List<Object?>).length;

  /// How long the recording lasts.
  Duration get duration =>
      Duration(microseconds: (json['durationUs']! as num).toInt());

  /// Screens opened during the recording, in order.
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
  /// A replay of [side] that drew [frames].
  AppReplay(this.side, this.frames, this.trace, this.isAfterReads);

  /// Reads the answer of the app's `ext.jankproof.replay` extension.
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

  /// `before` or `after`.
  final String side;

  /// Frames drawn during the replay, each with its screen.
  final List<FrameSample> frames;

  /// What the replay did, for the replay check.
  final ReplayTrace trace;

  /// How often the app read `JankProof.isAfter` during this replay.
  final int isAfterReads;

  /// The frames and trace, as the engine takes them.
  ReplayFrames get replayFrames => ReplayFrames(frames: frames, trace: trace);
}

/// The app refused a request; [message] is plain English for the user.
class LinkFailure implements Exception {
  /// A failure with a short machine-readable [code].
  LinkFailure(this.code, this.message);

  /// Short id such as `not_profile` or `no_frames`.
  final String code;

  /// What went wrong, in plain English.
  final String message;

  @override
  String toString() => message;
}

/// Everything JankProof (the DevTools tab and the MCP server) needs from
/// the running app. [VmAppLink] is the real one; tests implement fakes.
abstract interface class AppLink {
  /// What the app is and what it supports.
  Future<AppInfo> info();

  /// Frames as they're drawn (batches).
  Stream<List<FrameSample>> get frames;

  /// Screen changes (app side only).
  Stream<RouteChange> get screenOpened;

  /// Leak reports: screen and its undisposed objects (Debug only).
  Stream<(String, Map<String, int>)> get leaks;

  /// Starts recording the user's input (the app restarts on its first
  /// screen when it can).
  Future<void> recordStart();

  /// Stops recording and returns what was recorded.
  Future<AppRecording> recordStop();

  /// Replays [recording] with `JankProof.isAfter` set for [side]
  /// (`before` or `after`) and returns the frames drawn.
  Future<AppReplay> replay(AppRecording recording, {required String side});

  /// Which functions ran on the UI thread while [frame] was built, from
  /// the VM's CPU samples. Empty when the VM no longer has samples for it.
  Future<FrameCode> frameCode(FrameSample frame);

  /// Stops listening to the app.
  void dispose();
}

/// Talks to the app over the VM service.
class VmAppLink implements AppLink {
  /// A link to the isolate [isolateId]. Call [start] before using it.
  VmAppLink(this.service, this.isolateId);

  /// The VM service connection.
  final VmService service;

  /// The app's main isolate.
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

  /// Starts listening to the app's events.
  Future<void> start() async {
    _sub = service.onExtensionEvent.listen(_onEvent);
    try {
      await service.streamListen(EventStreams.kExtension);
    } on RPCError catch (e) {
      // 103: DevTools is already listening to this stream, which is fine.
      if (e.code != 103) rethrow;
    }
  }

  /// Events come from the app, which may be a different package:jankproof
  /// version. An event in an unexpected shape is skipped, never thrown
  /// inside the stream listener.
  void _onEvent(Event e) {
    if (e.isolate?.id != isolateId) return;
    try {
      _handle(e);
    } on TypeError {
      // A missing or differently typed field: skip the event.
    } on FormatException {
      // Not valid data: skip the event.
    } on ArgumentError {
      // For example an unknown build mode name: skip the event.
    }
  }

  void _handle(Event e) {
    final data = e.extensionData?.data ?? const <String, Object?>{};
    switch (e.extensionKind) {
      case 'jankproof.frames':
        final frames = [
          for (final f in data['frames']! as List<Object?>)
            FrameSample.fromJson((f! as Map).cast<String, Object?>()),
        ];
        _appFrames = true;
        _frames.add(frames);
      case 'Flutter.Frame' when !_appFrames:
        // Zero-config mode: Flutter's own frame event, times in µs.
        final frame = FrameSample(
          startMicros: (data['startTime']! as num).toInt(),
          uiMs: (data['build']! as num) / 1000,
          rasterMs: (data['raster']! as num) / 1000,
        );
        _frames.add([frame]);
      case 'jankproof.route':
        final op = data['op'];
        if (op == 'push' || op == 'replace') {
          final change = RouteChange(
            atMicros: (data['at']! as num).toInt(),
            route: data['route']! as String,
          );
          _screens.add(change);
        }
      case 'jankproof.leaks':
        final leak = (
          data['route']! as String,
          {
            for (final MapEntry(:key, :value)
                in (data['objects']! as Map).cast<String, Object?>().entries)
              key: (value! as num).toInt(),
          },
        );
        _leaks.add(leak);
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

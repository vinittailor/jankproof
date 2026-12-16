import 'dart:convert';
import 'dart:io';

import 'package:jankproof_mcp/vm.dart';
import 'package:vm_service/vm_service_io.dart';

import 'launcher.dart';

/// Opens a link to the app at a `ws://` VM service address.
typedef Connector =
    Future<(AppLink link, Future<void> Function() close)> Function(String ws);

/// The real [Connector]: connects to the VM service at [ws] and links to
/// the app's main isolate.
Future<(AppLink, Future<void> Function())> connectVm(String ws) async {
  final service = await vmServiceConnectUri(ws);
  final isolates = (await service.getVM()).isolates ?? const [];
  if (isolates.isEmpty) {
    await service.dispose();
    throw LinkFailure('no_isolate', 'The app at $ws has no Dart isolate.');
  }
  final main = isolates.firstWhere(
    (i) => i.name == 'main',
    orElse: () => isolates.first,
  );
  final link = VmAppLink(service, main.id!);
  await link.start();
  return (
    link as AppLink,
    () async {
      link.dispose();
      await service.dispose();
    },
  );
}

/// Turns what a person or a log gives (`http://127.0.0.1:PORT/TOKEN=/`, a
/// DevTools link with `?uri=...`, a `ws://` address, or a bare
/// `127.0.0.1:PORT/TOKEN=/`) into the `ws://` address the VM service wants.
///
/// Throws a [FormatException] for anything that can't be one.
String normalizeVmUri(String input) {
  var s = input.trim();
  if (s.isEmpty) throw const FormatException('No address given.');
  s = _withScheme(s);
  final inner = Uri.tryParse(s)?.queryParameters['uri'];
  if (inner != null && inner.isNotEmpty) s = _withScheme(inner.trim());
  var uri = Uri.parse(s);
  final scheme = switch (uri.scheme) {
    'http' || 'ws' => 'ws',
    'https' || 'wss' => 'wss',
    final other => throw FormatException(
      'A VM service address starts with http://, https://, ws:// or wss://, '
      'not $other://.',
      input,
    ),
  };
  if (uri.host.isEmpty) {
    throw FormatException('The address has no host.', input);
  }
  var path = uri.path;
  final devtools = path.indexOf('/devtools');
  if (devtools >= 0) path = path.substring(0, devtools);
  if (path.endsWith('/')) path = path.substring(0, path.length - 1);
  if (!path.endsWith('/ws')) path = '$path/ws';
  uri = uri.replace(scheme: scheme, path: path, query: '');
  return uri.toString().replaceFirst(RegExp(r'\?$'), '');
}

/// `localhost:8181/x` parses with `localhost` as its scheme, and
/// `127.0.0.1:8181` doesn't parse at all, so add `ws://` when the input has
/// no `scheme://`.
String _withScheme(String s) =>
    RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*://').hasMatch(s) ? s : 'ws://$s';

/// True when [host] is this computer (`localhost`, `127.x.x.x` or `::1`).
bool isLoopbackHost(String host) {
  final h = host.toLowerCase();
  if (h == 'localhost' || h == '::1' || h == '[::1]') return true;
  final ip = InternetAddress.tryParse(h);
  return ip != null && ip.isLoopback;
}

/// What the AI assistant is working with: the app it's connected to (and
/// started, if it did), and the recording saved in the project.
class AgentSession {
  /// A session for the Flutter app in [projectDir] (default: the current
  /// folder).
  AgentSession({
    String? projectDir,
    this.connector = connectVm,
    this.launcher = const FlutterLauncher(),
  }) : _projectDir = projectDir ?? Directory.current.path;

  String _projectDir;

  /// How to connect to an app.
  final Connector connector;

  /// How to start and stop an app.
  final FlutterLauncher launcher;

  AppLink? _link;
  AppInfo? _info;
  String? _vmUri;
  RunningApp? _app;
  String? _lastDevice;
  Future<void> Function()? _close;

  /// The Flutter app folder; the recording is kept in it.
  String get projectDir => _projectDir;

  /// The connected app, or null.
  AppLink? get link => _link;

  /// Facts about the connected app, or null.
  AppInfo? get info => _info;

  /// The `ws://` address connected to, or null.
  String? get vmUri => _vmUri;

  /// The app this session started, or null.
  RunningApp? get app => _app;

  /// The device the last start used, reused by a restart.
  String? get lastDevice => _lastDevice;

  /// True when connected to an app.
  bool get connected => _link != null;

  /// Connects to the app at [uri] (any form [normalizeVmUri] takes).
  Future<AppInfo> connect(String uri) async {
    final ws = normalizeVmUri(uri);
    await disconnect();
    final (l, close) = await connector(ws);
    _link = l;
    _close = close;
    _vmUri = ws;
    return _info = await l.info();
  }

  /// Drops the connection; the app keeps running.
  Future<void> disconnect() async {
    final close = _close;
    _link = null;
    _info = null;
    _vmUri = null;
    _close = null;
    if (close != null) await close();
  }

  /// Runs the app in profile mode and connects to it. [device] and
  /// [projectDir] are checked before anything starts; the launch stops
  /// when [cancelled] completes.
  Future<AppInfo> startApp({
    String? device,
    String? projectDir,
    Future<void>? cancelled,
  }) async {
    if (device != null) checkDeviceId(device);
    final dir = resolveProjectDir(projectDir ?? _projectDir);
    _projectDir = dir;
    _lastDevice = device ?? _lastDevice;
    final running = await launcher.start(
      projectDir: dir,
      device: _lastDevice,
      cancelled: cancelled,
    );
    _app = running;
    return connect(running.wsUri);
  }

  /// Disconnects and stops the app this session started, if any.
  Future<void> stopApp() async {
    final running = _app;
    _app = null;
    await disconnect();
    if (running != null) await launcher.stop(running);
  }

  /// Where the recording is kept, so it survives restarts and sessions.
  File get recordingFile => File(
    [_projectDir, '.jankproof', 'recording.json'].join(Platform.pathSeparator),
  );

  /// The saved recording, or null when there is none or it can't be read.
  AppRecording? loadRecording() {
    final f = recordingFile;
    if (!f.existsSync()) return null;
    try {
      final json = jsonDecode(f.readAsStringSync());
      if (json is! Map) return null;
      final rec = AppRecording(json.cast<String, Object?>());
      // Read the fields once so a damaged file fails here, not later.
      rec.inputCount;
      rec.duration;
      rec.screensOpened;
      return rec;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  /// Saves [rec] in [recordingFile].
  void saveRecording(AppRecording rec) {
    final f = recordingFile;
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(rec.json));
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:jankproof_mcp/vm.dart';
import 'package:vm_service/vm_service_io.dart';

import 'launcher.dart';

/// Opens a link to the app at a `ws://` VM service address.
typedef Connector =
    Future<(AppLink link, Future<void> Function() close)> Function(String ws);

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
/// DevTools link with `?uri=...`, or a `ws://` address) into the `ws://`
/// address the VM service wants.
String normalizeVmUri(String input) {
  var s = input.trim();
  final parsed = Uri.tryParse(s);
  final inner = parsed?.queryParameters['uri'];
  if (inner != null && inner.isNotEmpty) s = inner;
  var uri = Uri.parse(s);
  final scheme = switch (uri.scheme) {
    'http' => 'ws',
    'https' => 'wss',
    '' => 'ws',
    final other => other,
  };
  var path = uri.path;
  final devtools = path.indexOf('/devtools');
  if (devtools >= 0) path = path.substring(0, devtools);
  if (path.endsWith('/')) path = path.substring(0, path.length - 1);
  if (!path.endsWith('/ws')) path = '$path/ws';
  uri = uri.replace(scheme: scheme, path: path, query: '');
  return uri.toString().replaceFirst(RegExp(r'\?$'), '');
}

/// What the AI assistant is working with: the app it's connected to (and
/// started, if it did), and the recording saved in the project.
class AgentSession {
  AgentSession({
    String? projectDir,
    this.connector = connectVm,
    this.launcher = const FlutterLauncher(),
  }) : projectDir = projectDir ?? Directory.current.path;

  String projectDir;
  final Connector connector;
  final FlutterLauncher launcher;

  AppLink? link;
  AppInfo? info;
  String? vmUri;
  RunningApp? app;
  String? lastDevice;
  Future<void> Function()? _close;

  bool get connected => link != null;

  Future<AppInfo> connect(String uri) async {
    await disconnect();
    final ws = normalizeVmUri(uri);
    final (l, close) = await connector(ws);
    link = l;
    _close = close;
    vmUri = ws;
    return info = await l.info();
  }

  Future<void> disconnect() async {
    final close = _close;
    link = null;
    info = null;
    vmUri = null;
    _close = null;
    if (close != null) await close();
  }

  Future<AppInfo> startApp({String? device, String? projectDir}) async {
    if (projectDir != null) this.projectDir = projectDir;
    lastDevice = device ?? lastDevice;
    final running = await launcher.start(
      projectDir: this.projectDir,
      device: lastDevice,
    );
    app = running;
    return connect(running.wsUri);
  }

  Future<void> stopApp() async {
    final running = app;
    app = null;
    await disconnect();
    if (running != null) await launcher.stop(running);
  }

  /// Where the recording is kept, so it survives restarts and sessions.
  File get recordingFile => File(
    [projectDir, '.jankproof', 'recording.json'].join(Platform.pathSeparator),
  );

  AppRecording? loadRecording() {
    final f = recordingFile;
    if (!f.existsSync()) return null;
    try {
      return AppRecording(
        (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>(),
      );
    } on FormatException {
      return null;
    }
  }

  void saveRecording(AppRecording rec) {
    final f = recordingFile;
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(rec.json));
  }
}

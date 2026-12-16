import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Starting the app failed; [message] says why in plain words.
class LaunchFailure implements Exception {
  /// A failure explained by [message].
  LaunchFailure(this.message);

  /// What went wrong, in plain English.
  final String message;

  @override
  String toString() => message;
}

final _deviceId = RegExp(r'^[A-Za-z0-9._:\-]+$');

/// Checks a device id for `flutter run -d` before it reaches a command line.
///
/// On Windows `flutter` is a batch file, so it runs through the shell and a
/// value such as `x & calc` would run a second command. Device ids
/// (`emulator-5554`, `windows`, `192.168.1.5:5555`, iOS UUIDs) only use
/// letters, digits and `. _ : -`. Throws a [LaunchFailure] otherwise.
String checkDeviceId(String device) {
  if (!_deviceId.hasMatch(device)) {
    throw LaunchFailure(
      'The device id "$device" is not valid. Use an id from '
      '`flutter devices` (letters, digits, dots, dashes, underscores and '
      'colons only), for example emulator-5554 or windows.',
    );
  }
  return device;
}

/// Returns [dir] as an absolute path with links resolved, or throws a
/// [LaunchFailure] when it isn't an existing folder.
String resolveProjectDir(String dir) {
  final d = Directory(dir);
  if (dir.trim().isEmpty || !d.existsSync()) {
    throw LaunchFailure(
      'The project folder "$dir" does not exist. Give the Flutter app '
      'folder (the one with pubspec.yaml).',
    );
  }
  return d.resolveSymbolicLinksSync();
}

/// Ends [process] and, on Windows, every process it started.
///
/// On Windows `flutter` runs through `cmd.exe`, so [Process.kill] would end
/// only the shell and leave Flutter and the app running.
Future<void> killProcessTree(Process process) async {
  if (Platform.isWindows) {
    try {
      await Process.run('taskkill', ['/PID', '${process.pid}', '/T', '/F']);
      return;
    } on ProcessException {
      // Fall back to killing the shell at least.
    }
  }
  process.kill();
}

/// An app started by [FlutterLauncher], still running.
class RunningApp {
  /// A started app.
  RunningApp({
    required this.process,
    required this.appId,
    required this.wsUri,
    required this.projectDir,
    this.deviceId,
  });

  /// The `flutter run --machine` process.
  final Process process;

  /// Flutter's id for the app, used to stop it.
  final String appId;

  /// The app's VM service address.
  final String wsUri;

  /// The folder the app was started from.
  final String projectDir;

  /// The device it runs on, as Flutter reported it.
  final String? deviceId;
}

/// Starts and stops `flutter run --profile` with Flutter's machine protocol
/// (one JSON message per line), which reports the VM service address.
class FlutterLauncher {
  /// A launcher that runs [flutter].
  const FlutterLauncher({this.flutter = 'flutter'});

  /// The `flutter` command to run.
  final String flutter;

  /// Runs the app in [projectDir] on [device] and waits for its VM service
  /// address. When [cancelled] completes first, the launch is stopped and a
  /// [LaunchFailure] thrown.
  Future<RunningApp> start({
    required String projectDir,
    String? device,
    Duration timeout = const Duration(minutes: 10),
    Future<void>? cancelled,
  }) async {
    if (device != null) checkDeviceId(device);
    final dir = resolveProjectDir(projectDir);
    final Process process;
    try {
      process = await Process.start(
        flutter,
        [
          'run',
          '--profile',
          '--machine',
          if (device != null) ...['-d', device],
        ],
        workingDirectory: dir,
        runInShell: Platform.isWindows,
      );
    } on ProcessException catch (e) {
      throw LaunchFailure(
        'Could not run "$flutter": ${e.message}. Is Flutter on the PATH?',
      );
    }
    final done = Completer<RunningApp>();
    final tail = <String>[];
    void keep(String line) {
      tail.add(line);
      if (tail.length > 30) tail.removeAt(0);
    }

    void fail(String message) {
      if (!done.isCompleted) done.completeError(LaunchFailure(message));
    }

    String? appId, deviceId;
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (!line.startsWith('[')) return keep(line);
          final Object? decoded;
          try {
            decoded = jsonDecode(line);
          } on FormatException {
            return keep(line);
          }
          if (decoded is! List) return;
          for (final m in decoded.whereType<Map<String, Object?>>()) {
            final p = m['params'];
            final params = p is Map
                ? p.cast<String, Object?>()
                : const <String, Object?>{};
            switch (m['event']) {
              case 'app.start':
                appId = params['appId'] as String?;
                deviceId = params['deviceId'] as String?;
              case 'app.debugPort' when !done.isCompleted:
                final id = appId ?? params['appId'];
                final ws = params['wsUri'];
                if (id is String && ws is String) {
                  done.complete(
                    RunningApp(
                      process: process,
                      appId: id,
                      wsUri: ws,
                      projectDir: dir,
                      deviceId: deviceId,
                    ),
                  );
                }
              case 'app.stop' when !done.isCompleted:
                fail(
                  'The app stopped while starting. '
                  '${params['error'] ?? ''}\n${tail.join('\n')}',
                );
              case 'daemon.logMessage':
                final msg = params['message'];
                if (msg is String) keep(msg);
            }
          }
        });
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(keep);
    unawaited(
      process.exitCode.then((code) {
        fail(
          'flutter run exited (code $code) before the app started:\n'
          '${tail.join('\n')}',
        );
      }),
    );
    if (cancelled != null) {
      unawaited(
        cancelled.then((_) async {
          if (done.isCompleted) return;
          await killProcessTree(process);
          fail('Starting the app was cancelled.');
        }),
      );
    }
    return done.future.timeout(
      timeout,
      onTimeout: () async {
        await killProcessTree(process);
        throw LaunchFailure(
          'The app did not start within ${timeout.inMinutes} minutes.\n'
          '${tail.join('\n')}',
        );
      },
    );
  }

  /// Asks Flutter to stop the app, then ends the process (and on Windows
  /// every process it started) if it doesn't stop within 15 seconds.
  Future<void> stop(RunningApp app) async {
    try {
      app.process.stdin.writeln(
        jsonEncode([
          {
            'id': 1,
            'method': 'app.stop',
            'params': {'appId': app.appId},
          },
        ]),
      );
      await app.process.exitCode.timeout(const Duration(seconds: 15));
    } catch (_) {
      await killProcessTree(app.process);
    }
  }
}

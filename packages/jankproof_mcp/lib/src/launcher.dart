import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Starting the app failed; [message] says why in plain words.
class LaunchFailure implements Exception {
  LaunchFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// An app started by [FlutterLauncher], still running.
class RunningApp {
  RunningApp({
    required this.process,
    required this.appId,
    required this.wsUri,
    required this.projectDir,
    this.deviceId,
  });

  final Process process;
  final String appId;
  final String wsUri;
  final String projectDir;
  final String? deviceId;
}

/// Starts and stops `flutter run --profile` with Flutter's machine protocol
/// (one JSON message per line), which reports the VM service address.
class FlutterLauncher {
  const FlutterLauncher({this.flutter = 'flutter'});

  /// The `flutter` command to run.
  final String flutter;

  Future<RunningApp> start({
    required String projectDir,
    String? device,
    Duration timeout = const Duration(minutes: 10),
  }) async {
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
        workingDirectory: projectDir,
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
            final params =
                (m['params'] as Map?)?.cast<String, Object?>() ??
                const <String, Object?>{};
            switch (m['event']) {
              case 'app.start':
                appId = params['appId'] as String?;
                deviceId = params['deviceId'] as String?;
              case 'app.debugPort' when !done.isCompleted:
                done.complete(
                  RunningApp(
                    process: process,
                    appId: appId ?? params['appId']! as String,
                    wsUri: params['wsUri']! as String,
                    projectDir: projectDir,
                    deviceId: deviceId,
                  ),
                );
              case 'app.stop' when !done.isCompleted:
                done.completeError(
                  LaunchFailure(
                    'The app stopped while starting. '
                    '${params['error'] ?? ''}\n${tail.join('\n')}',
                  ),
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
        if (!done.isCompleted) {
          done.completeError(
            LaunchFailure(
              'flutter run exited (code $code) before the app started:\n'
              '${tail.join('\n')}',
            ),
          );
        }
      }),
    );
    return done.future.timeout(
      timeout,
      onTimeout: () {
        process.kill();
        throw LaunchFailure(
          'The app did not start within ${timeout.inMinutes} minutes.\n'
          '${tail.join('\n')}',
        );
      },
    );
  }

  /// Asks Flutter to stop the app, then ends the process.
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
      app.process.kill();
    }
  }
}

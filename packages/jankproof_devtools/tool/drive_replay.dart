// Drives a running app over the VM service the way the Prove view will:
// replays a scripted scenario several times, alternating before/after, and
// feeds the results to the engine.
//
// Run the example in profile mode, then:
//   dart run tool/drive_replay.dart ws://127.0.0.1:PORT/TOKEN=/ws [pairs]
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:jankproof_engine/jankproof_engine.dart';
import 'package:vm_service/vm_service_io.dart';

Future<void> main(List<String> args) async {
  final service = await vmServiceConnectUri(args[0]);
  final pairs = args.length > 1 ? int.parse(args[1]) : 3;
  final vm = await service.getVM();
  final isolate = vm.isolates!.first.id!;

  Future<Map<String, Object?>> call(
    String method, [
    Map<String, String> params = const {},
  ]) async {
    final r = await service.callServiceExtension(
      method,
      isolateId: isolate,
      args: params,
    );
    final json = r.json!;
    if (json['ok'] != true) {
      throw StateError('$method failed: ${json['message']}');
    }
    return json;
  }

  final info = await call('ext.jankproof.info');
  print('info: ${jsonEncode(info)}');
  final window = info['window']! as Map<String, Object?>;
  final w = (window['w']! as num).toDouble();
  final h = (window['h']! as num).toDouble();

  // Fling the list, open a row, scroll it once loaded, go Back.
  final inputs = <Map<String, Object>>[];
  void drag(int gesture, int atMs, double x, double fromY, double toY) {
    inputs.add(_input('down', atMs, x, fromY, gesture));
    for (var i = 1; i <= 10; i++) {
      inputs.add(
        _input(
          'move',
          atMs + 16 * i,
          x,
          fromY + (toY - fromY) * i / 10,
          gesture,
        ),
      );
    }
    inputs.add(_input('up', atMs + 176, x, toY, gesture));
  }

  void tap(int gesture, int atMs, double x, double y) {
    inputs
      ..add(_input('down', atMs, x, y, gesture))
      ..add(_input('up', atMs + 60, x, y, gesture));
  }

  drag(0, 0, w / 2, h * 0.8, h * 0.3);
  tap(1, 1500, w / 2, 200);
  drag(2, 2500, w / 2, h * 0.8, h * 0.4);
  tap(3, 3500, 28, 28);
  final recording = jsonEncode({
    'version': 1,
    'inputs': inputs,
    'durationUs': 4500000,
    'window': {'w': w, 'h': h},
    'screensOpened': ['/detail'],
    'pops': 1,
  });

  const traceRecording = ReplayTrace(
    screensOpened: ['/detail'],
    durationMs: 4500,
  );
  final budget = FrameBudget.fromRefreshRate(120);
  final before = <ReplayFrames>[], after = <ReplayFrames>[];
  for (var i = 0; i < pairs * 2; i++) {
    final side = i.isEven ? 'before' : 'after';
    final r = await call('ext.jankproof.replay', {
      'recording': recording,
      'side': side,
    });
    final t = r['trace']! as Map<String, Object?>;
    final dump = Platform.environment['JANKPROOF_DUMP'];
    if (dump != null) {
      File('$dump/run_$i.json').writeAsStringSync(jsonEncode(r));
    }
    final frames = [
      for (final f in r['frames']! as List<Object?>)
        FrameSample.fromJson(f! as Map<String, Object?>),
    ];
    final m = RunMetrics.fromFrames(frames, budget);
    final routes = <String, int>{};
    for (final f in frames) {
      routes[f.route ?? '(none)'] = (routes[f.route ?? '(none)'] ?? 0) + 1;
    }
    print(
      '$side: ${m.frameCount} frames, ${m.measuredRefreshHz.toStringAsFixed(0)} Hz, '
      'p90 UI ${m.p90Ui.toStringAsFixed(2)} ms, p90 raster '
      '${m.p90Raster.toStringAsFixed(2)} ms, screens ${t['screensOpened']}, '
      'waited ${(t['waitedMs']! as num).round()} ms '
      '(${t['framesWhileLoading']} frames left out), '
      'early touches ${t['touchesBeforeReady']}, back failures '
      '${t['backFailures']}, duration ${(t['durationMs']! as num).round()} ms, '
      'late ${(r['maxLatenessMs']! as num).toStringAsFixed(1)} ms, '
      'frames by screen $routes',
    );
    final trace = ReplayTrace(
      screensOpened: [
        for (final s in t['screensOpened']! as List<Object?>) s! as String,
      ],
      durationMs: (t['durationMs']! as num).toDouble(),
      waitedMs: (t['waitedMs']! as num).toDouble(),
      touchesBeforeReady: (t['touchesBeforeReady']! as num).toInt(),
      backFailures: (t['backFailures']! as num).toInt(),
    );
    (i.isEven ? before : after).add(ReplayFrames(frames: frames, trace: trace));
  }
  final results = proveEachScreen(
    recording: traceRecording,
    before: before,
    after: after,
    budget: budget,
    policy: ProvePolicy(minPairs: pairs),
  );
  for (final MapEntry(key: screen, value: r) in results.entries) {
    final name = screen.isEmpty ? 'Whole scenario' : 'Screen $screen';
    print('\n$name: ${r.verdict}\n  ${r.evidence}');
    for (final n in [...r.notes, ...r.issues.map((i) => '$i')]) {
      print('  note: $n');
    }
  }
  await service.dispose();
  exit(0);
}

Map<String, Object> _input(String type, int ms, double x, double y, int g) => {
  'type': type,
  't': ms * 1000,
  'x': x,
  'y': y,
  'g': g,
};

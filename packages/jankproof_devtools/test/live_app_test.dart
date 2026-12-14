// End-to-end check against a real running app: the tab's own link and
// Prove controller, over the VM service. Skipped unless JANKPROOF_VM_URI
// is set to the app's ws:// address. Use the example app in profile mode:
//
//   cd example; flutter run --profile -d windows
//   $env:JANKPROOF_VM_URI = 'ws://127.0.0.1:PORT/TOKEN=/ws'
//   cd packages/jankproof_devtools; flutter test test/live_app_test.dart
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jankproof_devtools/src/link.dart';
import 'package:jankproof_devtools/src/prove_controller.dart';
import 'package:jankproof_engine/jankproof_engine.dart';
import 'package:vm_service/vm_service_io.dart';

void main() {
  final uri = Platform.environment['JANKPROOF_VM_URI'];

  test(
    'proves the example app\'s isAfter change on the home screen',
    () async {
      final service = await vmServiceConnectUri(uri!);
      final isolate = (await service.getVM()).isolates!.first.id!;
      final link = VmAppLink(service, isolate);
      await link.start();
      addTearDown(() async {
        link.dispose();
        await service.dispose();
      });

      final info = await link.info();
      expect(info.deepMode, isTrue);
      expect(info.buildMode, BuildMode.profile);
      expect(info.protocolMismatch, isFalse);
      expect(info.refreshHz, greaterThan(20));

      // ignore: avoid_print
      print(
        'device: ${info.buildMode.name}, ${info.refreshHz.round()} Hz, '
        'emulator ${info.isEmulator}',
      );
      final live = <FrameSample>[];
      final sub = link.frames.listen(live.addAll);
      addTearDown(sub.cancel);

      final prove = ProveController(link, info);
      prove.recording = _scenario(
        await service
            .callServiceExtension('ext.jankproof.info', isolateId: isolate)
            .then((r) => r.json!),
      );
      await prove.prove();

      expect(prove.error, isNull);
      expect(prove.phase, ProvePhase.done);
      final results = prove.results!;
      for (final MapEntry(:key, :value) in results.entries) {
        // ignore: avoid_print
        print(
          '${key.isEmpty ? 'whole' : key} [${value.headline.label}]: '
          '${value.verdict} ${value.evidence}',
        );
        for (final MapEntry(key: m, value: c) in value.comparisons.entries) {
          // ignore: avoid_print
          print(
            '    ${m.label}: ${c.beforeMedian.toStringAsFixed(2)} -> '
            '${c.afterMedian.toStringAsFixed(2)} ms, '
            '${c.medianChangePct.toStringAsFixed(0)}%, '
            '${c.faster}/${c.pairs} faster, p=${c.pValue.toStringAsFixed(3)} '
            'changes ${c.changesPct.map((x) => x.round()).toList()}',
          );
        }
        for (final n in value.notes) {
          // ignore: avoid_print
          print('    note: $n');
        }
      }
      expect(results['/']!.status, ProveStatus.improved);
      expect(
        results['/detail']!.status,
        ProveStatus.improved,
        reason: 'the blur is gone in after',
      );
      expect(
        prove.warnings.where((w) => w.contains('never read')),
        isEmpty,
        reason: 'the example reads isAfter',
      );
      for (final w in prove.warnings) {
        // ignore: avoid_print
        print('warning: $w');
      }
      expect(live, isNotEmpty, reason: 'frame events reach the tab');
      // All but the blank frames drawn while restarting the app.
      final named = live.where((f) => f.route != null).length;
      expect(named / live.length, greaterThan(0.9));
    },
    skip: uri == null
        ? 'Set JANKPROOF_VM_URI to run against a live app'
        : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test(
    'a slow frame points at the slow function in the app\'s code',
    () async {
      final service = await vmServiceConnectUri(uri!);
      final isolate = (await service.getVM()).isolates!.first.id!;
      final link = VmAppLink(service, isolate);
      await link.start();
      addTearDown(() async {
        link.dispose();
        await service.dispose();
      });
      final info = await service
          .callServiceExtension('ext.jankproof.info', isolateId: isolate)
          .then((r) => r.json!);
      // "before" builds the slow home rows (_slowLabel).
      final replay = await link.replay(_scenario(info), side: 'before');
      final home = replay.frames.where((f) => f.route == '/').toList()
        ..sort((a, b) => b.uiMs.compareTo(a.uiMs));
      final code = await link.frameCode(home.first);
      // ignore: avoid_print
      print(
        'slowest home frame ${home.first.uiMs.toStringAsFixed(1)} ms, '
        '${code.samples} samples: '
        '${code.yourCode.map((s) => '${s.frame.name} ${s.frame.shortLocation} '
            '${s.sharePct.round()}%').join('; ')}',
      );
      expect(code.samples, greaterThan(0));
      expect(code.yourCode.first.frame.name, '_slowLabel');
      expect(
        code.yourCode.first.frame.shortLocation,
        startsWith('lib/main.dart:'),
      );
    },
    skip: uri == null
        ? 'Set JANKPROOF_VM_URI to run against a live app'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

/// Fling the list, open a row, scroll it once loaded, go Back (the same
/// scenario as tool/drive_replay.dart).
AppRecording _scenario(Map<String, Object?> info) {
  final window = info['window']! as Map<String, Object?>;
  final w = (window['w']! as num).toDouble();
  final h = (window['h']! as num).toDouble();
  // The Back button sits below the status bar on phones.
  final top = (info['topInset'] as num?)?.toDouble() ?? 0;
  final inputs = <Map<String, Object>>[];
  Map<String, Object> input(String type, int ms, double x, double y, int g) => {
    'type': type,
    't': ms * 1000,
    'x': x,
    'y': y,
    'g': g,
  };
  void drag(int g, int at, double fromY, double toY) {
    inputs.add(input('down', at, w / 2, fromY, g));
    for (var i = 1; i <= 10; i++) {
      inputs.add(
        input('move', at + 16 * i, w / 2, fromY + (toY - fromY) * i / 10, g),
      );
    }
    inputs.add(input('up', at + 176, w / 2, toY, g));
  }

  drag(0, 0, h * 0.8, h * 0.3);
  inputs
    ..add(input('down', 1500, w / 2, 200, 1))
    ..add(input('up', 1560, w / 2, 200, 1));
  drag(2, 2500, h * 0.8, h * 0.4);
  inputs
    ..add(input('down', 3500, 28, top + 28, 3))
    ..add(input('up', 3560, 28, top + 28, 3));
  return AppRecording({
    'version': 1,
    'inputs': inputs,
    'durationUs': 4500000,
    'window': {'w': w, 'h': h},
    'screensOpened': ['/detail'],
    'pops': 1,
  });
}

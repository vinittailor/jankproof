import 'package:flutter_test/flutter_test.dart';
import 'package:jankproof_devtools/src/link.dart';
import 'package:jankproof_devtools/src/live_controller.dart';
import 'package:jankproof_devtools/src/prove_controller.dart';
import 'package:jankproof_engine/jankproof_engine.dart';

import 'fake_link.dart';

void main() {
  group('Prove', () {
    test('records, warms up, alternates sides and finds the change', () async {
      final link = FakeLink();
      final c = ProveController(link, profileInfo, pairs: 6);
      await c.startRecording();
      expect(c.phase, ProvePhase.recording);
      await c.stopRecording();
      expect(c.phase, ProvePhase.recorded);

      await c.prove();
      expect(c.phase, ProvePhase.done);
      expect(c.error, isNull);
      // 2 warm-up runs per side, then 6 pairs, strictly alternating.
      expect(link.sides.length, 4 + 12);
      for (var i = 0; i < link.sides.length; i++) {
        expect(link.sides[i], i.isEven ? 'before' : 'after');
      }
      final results = c.results!;
      expect(results['/']!.status, ProveStatus.improved);
      expect(results['/detail']!.status, ProveStatus.noClearChange);
      expect(results[''], isNotNull);
      expect(c.warnings, isEmpty);
    });

    test('replaces pairs the replay check throws out', () async {
      // Replays 0-3 are warm-up; 4 and 7 are in measured pairs 1 and 2.
      final link = FakeLink(sixtyHzReplays: {4, 7});
      final c = ProveController(link, profileInfo, pairs: 6);
      await c.startRecording();
      await c.stopRecording();
      await c.prove();
      expect(c.results!['']!.pairsUsed, 6);
      expect(c.results!['']!.pairsDropped, 2);
      expect(c.results!['/']!.status, ProveStatus.improved);
      expect(link.sides.length, 4 + 16, reason: '6 pairs plus 2 replacements');
      expect(c.warnings.single, contains('ran 8 pairs instead of 6'));
    });

    test('warns when the app never reads isAfter', () async {
      final c = ProveController(
        FakeLink(afterFactor: 1, readsIsAfter: false),
        profileInfo,
        pairs: 6,
      );
      await c.startRecording();
      await c.stopRecording();
      await c.prove();
      expect(c.warnings.single, contains('never read JankProof.isAfter'));
    });

    test('shows the app\'s reason when it refuses', () async {
      final link = FakeLink()
        ..failRecordStart = LinkFailure(
          'busy',
          'JankProof is already replaying.',
        );
      final c = ProveController(link, profileInfo);
      await c.startRecording();
      expect(c.phase, ProvePhase.failed);
      expect(c.error, 'JankProof is already replaying.');
    });

    test('cancel stops after the current replay', () async {
      final link = FakeLink();
      final c = ProveController(link, profileInfo, pairs: 6);
      await c.startRecording();
      await c.stopRecording();
      final running = c.prove();
      c.cancel();
      await running;
      expect(c.phase, ProvePhase.recorded);
      expect(c.results, isNull);
      expect(link.sides.length, lessThan(3));
    });

    test('is blocked in zero-config and Debug mode', () {
      const zeroConfig = AppInfo(
        deepMode: false,
        buildMode: BuildMode.profile,
        refreshHz: 60,
      );
      const debug = AppInfo(
        deepMode: true,
        buildMode: BuildMode.debug,
        refreshHz: 60,
      );
      expect(
        ProveController(FakeLink(), zeroConfig).blockedReason,
        contains('JankProof.wrap'),
      );
      expect(
        ProveController(FakeLink(), debug).blockedReason,
        contains('Debug'),
      );
      expect(ProveController(FakeLink(), profileInfo).blockedReason, isNull);
    });
  });

  group('Live', () {
    test('summarises screens and finds the slow one', () async {
      final link = FakeLink();
      final live = LiveController(link, profileInfo);
      addTearDown(live.dispose);
      link.framesOut.add([
        for (var i = 0; i < 100; i++)
          FrameSample(
            startMicros: i * 8333,
            uiMs: i.isEven ? 12 : 3,
            rasterMs: 2,
            route: '/feed',
          ),
        for (var i = 100; i < 200; i++)
          FrameSample(startMicros: i * 8333, uiMs: 2, rasterMs: 2, route: '/'),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(live.screens.first.screen, '/feed');
      expect(live.screens.first.jankPct, 50);
      expect(live.screens.first.cause, 'UI');
      expect(live.findings.map((f) => f.rule), contains('R1'));
    });

    test('leaves out unnamed restart frames when screens are named', () {
      final rows = LiveController.summarize([
        const FrameSample(startMicros: 0, uiMs: 1, rasterMs: 1, route: '/'),
        const FrameSample(startMicros: 1, uiMs: 1, rasterMs: 1),
      ], const FrameBudget.fromRefreshRate(120));
      expect(rows.map((r) => r.screen), ['/']);
      final zeroConfig = LiveController.summarize([
        const FrameSample(startMicros: 0, uiMs: 1, rasterMs: 1),
      ], const FrameBudget.fromRefreshRate(120));
      expect(zeroConfig.single.screen, 'All frames');
    });

    test('ignores frames while Prove is replaying', () async {
      final link = FakeLink();
      final live = LiveController(link, profileInfo)..paused = true;
      addTearDown(live.dispose);
      link.framesOut.add([
        const FrameSample(startMicros: 0, uiMs: 1, rasterMs: 1),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(live.frames, isEmpty);
    });

    test('turns leak reports into cards', () async {
      final link = FakeLink();
      final live = LiveController(link, profileInfo);
      addTearDown(live.dispose);
      link.leaksOut.add(('/detail', {'AnimationController': 1}));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(live.findings.single.rule, 'L1');
    });
  });
}

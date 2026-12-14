import 'dart:async';

import 'package:jankproof_devtools/src/link.dart';
import 'package:jankproof_engine/jankproof_engine.dart';

const profileInfo = AppInfo(
  deepMode: true,
  buildMode: BuildMode.profile,
  refreshHz: 120,
  canReset: true,
  protocol: supportedProtocol,
);

final testRecording = AppRecording({
  'version': 1,
  'inputs': [
    {'type': 'down', 't': 0, 'x': 10, 'y': 10, 'g': 0},
  ],
  'durationUs': 4000000,
  'window': {'w': 400, 'h': 800},
  'screensOpened': ['/detail'],
  'pops': 1,
});

/// Replays draw 200 frames on "/" and 100 on "/detail". The "after" side
/// makes "/" [afterFactor] times as slow; "/detail" never changes.
class FakeLink implements AppLink {
  FakeLink({
    this.afterFactor = 0.9,
    this.readsIsAfter = true,
    this.sixtyHzReplays = const {},
  });

  /// Replay numbers (counting from 0) during which the screen runs at
  /// 60 Hz instead of 120 Hz, like Windows' variable refresh rate.
  final Set<int> sixtyHzReplays;

  final double afterFactor;
  final bool readsIsAfter;
  final framesOut = StreamController<List<FrameSample>>.broadcast();
  final screensOut = StreamController<RouteChange>.broadcast();
  final leaksOut = StreamController<(String, Map<String, int>)>.broadcast();
  final sides = <String>[];
  LinkFailure? failRecordStart;
  int _calls = 0;

  @override
  Stream<List<FrameSample>> get frames => framesOut.stream;
  @override
  Stream<RouteChange> get screenOpened => screensOut.stream;
  @override
  Stream<(String, Map<String, int>)> get leaks => leaksOut.stream;

  @override
  Future<AppInfo> info() async => profileInfo;

  @override
  Future<void> recordStart() async {
    if (failRecordStart != null) throw failRecordStart!;
  }

  @override
  Future<AppRecording> recordStop() async => testRecording;

  @override
  Future<AppReplay> replay(
    AppRecording recording, {
    required String side,
  }) async {
    sides.add(side);
    final gap = sixtyHzReplays.contains(_calls) ? 16667 : 8333;
    // Small wobble so pairs aren't identical.
    final wobble = 1 + ((_calls++ % 3) - 1) * 0.01;
    final home = 4.0 * wobble * (side == 'after' ? afterFactor : 1);
    final detail = 3.0 * (1 + ((_calls % 5) - 2) * 0.03);
    return AppReplay(
      side,
      [
        for (var i = 0; i < 200; i++)
          FrameSample(
            startMicros: i * gap,
            uiMs: home,
            rasterMs: 2,
            route: '/',
          ),
        for (var i = 200; i < 300; i++)
          FrameSample(
            startMicros: i * gap,
            uiMs: detail,
            rasterMs: 2,
            route: '/detail',
          ),
      ],
      testRecording.trace,
      side == 'after' && readsIsAfter ? 3 : 0,
    );
  }

  /// What [frameCode] answers.
  FrameCode code = FrameCode.empty;
  final codeRequests = <FrameSample>[];

  @override
  Future<FrameCode> frameCode(FrameSample frame) async {
    codeRequests.add(frame);
    return code;
  }

  @override
  void dispose() {}
}

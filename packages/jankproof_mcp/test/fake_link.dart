import 'dart:async';

import 'package:jankproof_mcp/vm.dart';

const fakeInfo = AppInfo(
  deepMode: true,
  buildMode: BuildMode.profile,
  refreshHz: 120,
  canReset: true,
  protocol: supportedProtocol,
);

final fakeRecording = AppRecording({
  'version': 1,
  'inputs': [
    {'type': 'down', 't': 0, 'x': 10, 'y': 10, 'g': 0},
    {'type': 'up', 't': 60000, 'x': 10, 'y': 10, 'g': 0},
  ],
  'durationUs': 4000000,
  'window': {'w': 400, 'h': 800},
  'screensOpened': <String>[],
  'pops': 0,
});

/// A configurable app. Every replay draws [frameCount] frames at 120 Hz on
/// [route]; "before" frames take [beforeUi] ms on the UI thread and
/// "after" ones [afterUi] ms. No wobble, so warm-up settles after one run
/// per side past the minimum.
class ConfigurableLink implements AppLink {
  ConfigurableLink({
    this.beforeUi = 10,
    this.afterUi = 5,
    this.frameCount = 120,
    this.route = '/',
    this.noFrameReplays = const {},
    this.sixtyHzReplays = const {},
  });

  final double beforeUi, afterUi;
  final int frameCount;
  final String? route;

  /// Replay numbers (from 0) that draw nothing.
  final Set<int> noFrameReplays;

  /// Replay numbers (from 0) during which the display runs at 60 Hz.
  final Set<int> sixtyHzReplays;

  final sides = <String>[];
  int replays = 0;

  @override
  Future<AppInfo> info() async => fakeInfo;
  @override
  Stream<List<FrameSample>> get frames => const Stream.empty();
  @override
  Stream<RouteChange> get screenOpened => const Stream.empty();
  @override
  Stream<(String, Map<String, int>)> get leaks => const Stream.empty();
  @override
  Future<void> recordStart() async {}
  @override
  Future<AppRecording> recordStop() async => fakeRecording;

  @override
  Future<AppReplay> replay(AppRecording r, {required String side}) async {
    final n = replays++;
    sides.add(side);
    final gap = sixtyHzReplays.contains(n) ? 16667 : 8333;
    final ui = side == 'after' ? afterUi : beforeUi;
    return AppReplay(
      side,
      [
        if (!noFrameReplays.contains(n))
          for (var i = 0; i < frameCount; i++)
            FrameSample(
              startMicros: i * gap,
              uiMs: ui,
              rasterMs: 2,
              route: route,
            ),
      ],
      r.trace,
      side == 'after' ? 2 : 0,
    );
  }

  @override
  Future<FrameCode> frameCode(FrameSample frame) async => FrameCode.empty;

  @override
  void dispose() {}
}

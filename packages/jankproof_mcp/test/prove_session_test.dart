import 'package:jankproof_mcp/vm.dart';
import 'package:test/test.dart';

import 'fake_link.dart';

void main() {
  FrameBudget budget() => fakeInfo.budget;

  test('a warm-up replay with no frames stops with a clear message', () async {
    final link = ConfigurableLink(noFrameReplays: {0, 1, 2, 3, 4, 5, 6, 7});
    final session = ProveSession(link, pairs: 6, budget: budget);
    await expectLater(
      session.run(fakeRecording),
      throwsA(
        isA<LinkFailure>()
            .having((e) => e.code, 'code', 'no_frames')
            .having((e) => e.message, 'message', contains('is it visible?')),
      ),
    );
    // Stopped at the first empty replay instead of running to maxRuns.
    expect(link.replays, 1);
  });

  test('settles after the minimum warm-up and measures the pairs', () async {
    final link = ConfigurableLink();
    final outcome = (await ProveSession(
      link,
      pairs: 6,
      budget: budget,
    ).run(fakeRecording))!;
    expect(link.replays, 4 + 12); // 2 warm-ups per side, then 6 pairs
    expect(outcome.pairsRun, 6);
    expect(outcome.results['/']!.status, ProveStatus.improved);
    expect(outcome.warnings, isEmpty);
  });

  test('a pair the replay check throws out is replaced', () async {
    // Replay 4 is the first measured "before": it runs at 60 Hz.
    final link = ConfigurableLink(sixtyHzReplays: {4});
    final outcome = (await ProveSession(
      link,
      pairs: 6,
      budget: budget,
    ).run(fakeRecording))!;
    expect(outcome.pairsRun, 7);
    expect(outcome.results['']!.pairsDropped, 1);
    expect(outcome.results['']!.pairsUsed, 6);
    expect(outcome.warnings.single, contains('ran 7 pairs instead of 6'));
  });

  test('cancel stops before the next replay', () async {
    final link = ConfigurableLink();
    final session = ProveSession(link, pairs: 6, budget: budget);
    session.cancel();
    expect(await session.run(fakeRecording), isNull);
    expect(link.replays, 0);
  });
}

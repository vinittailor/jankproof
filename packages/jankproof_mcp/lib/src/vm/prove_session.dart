import 'dart:math' as math;

import '../../engine.dart';
import 'link.dart';

/// What a Prove says when a warm-up replay drew no frames.
const noFramesMessage =
    'The app drew no frames during the replay; is it visible? Bring the '
    'app to the front, keep the screen awake and on, then prove again.';

/// Which part of a Prove is running.
enum ProveStage {
  /// Replaying until runs settle; not measured.
  warmingUp,

  /// Replaying the measured before/after pairs.
  measuring,
}

/// What a finished Prove found.
class ProveOutcome {
  /// A finished Prove.
  const ProveOutcome({
    required this.results,
    required this.warnings,
    required this.pairsRun,
  });

  /// Result per screen; key `''` is the whole scenario.
  final Map<String, ProveResult> results;

  /// Things to know about the run as a whole.
  final List<String> warnings;

  /// Before/after pairs replayed, including ones the replay check threw
  /// out and replaced.
  final int pairsRun;
}

/// One Prove: replays a recording "before" and "after" (A B A B ...) in one
/// profile build that switches on `JankProof.isAfter`, warming up first and
/// replacing pairs the replay check throws out, then compares per screen.
///
/// Used by the DevTools tab and the MCP server, so both give the same
/// answer. [LinkFailure] propagates to the caller, including one with code
/// `no_frames` when a warm-up replay draws nothing (the app is hidden).
class ProveSession {
  /// A Prove over [link] with [pairs] measured pairs.
  ProveSession(
    this.link, {
    this.pairs = 10,
    this.warmup = const WarmupPolicy(),
    required this.budget,
  });

  /// The app.
  final AppLink link;

  /// Before/after pairs to measure (more when some are thrown out).
  final int pairs;

  /// When warm-up can stop.
  final WarmupPolicy warmup;

  /// The budget verdicts are worded against.
  final FrameBudget Function() budget;

  bool _cancel = false;

  /// Stops after the replay that is running now.
  void cancel() => _cancel = true;

  /// True once [cancel] was called.
  bool get cancelled => _cancel;

  /// Runs the Prove. Returns null when [cancel] was called.
  Future<ProveOutcome?> run(
    AppRecording rec, {
    void Function(String text, double fraction, ProveStage stage)? onProgress,
  }) async {
    final warnings = <String>[];
    void progress(String text, double value, ProveStage stage) =>
        onProgress?.call(text, value, stage);
    if (pairs < 1) {
      throw ArgumentError.value(pairs, 'pairs', 'must be 1 or more');
    }

    // Warm-up: replay both sides until each settles (two runs in a row
    // agree), so cold caches and first-run compilation don't skew the
    // first pairs.
    final history = {'before': <double>[], 'after': <double>[]};
    var run = 0;
    while (true) {
      if (_cancel) return null;
      final states = {
        for (final e in history.entries) e.key: warmup.check(e.value),
      };
      if (states.values.every((s) => s.done)) {
        if (states.values.any((s) => s == WarmupState.gaveUp)) {
          warnings.add(
            "Warm-up runs kept changing, so the app or machine wasn't "
            'steady (phones often speed up or slow down their processor '
            'as they warm). Close other apps, keep the app on screen and '
            'let the device rest a minute, then prove again for a firmer '
            'answer.',
          );
        }
        break;
      }
      final side = run.isEven ? 'before' : 'after';
      run++;
      progress('Warming up: run $run ("$side")', 0, ProveStage.warmingUp);
      final r = await link.replay(rec, side: side);
      final m = RunMetrics.fromFrames(r.frames, budget());
      final value = m.p90Ui > m.p90Raster ? m.p90Ui : m.p90Raster;
      if (m.frameCount == 0 || value.isNaN) {
        // Without frames there is nothing to measure, and warm-up would
        // only run to its limit and blame an unsteady machine.
        throw LinkFailure('no_frames', noFramesMessage);
      }
      history[side]!.add(value);
    }

    final before = <ReplayFrames>[], after = <ReplayFrames>[];
    var afterReads = 0;
    final policy = ProvePolicy(minPairs: math.min(pairs, 6));
    // Pairs the replay check throws out (the screen dropped to 60 Hz, the
    // window was hidden) are replaced, up to half as many again.
    final maxPairs = pairs + (pairs + 1) ~/ 2;
    var target = pairs;
    Map<String, ProveResult> compared;
    while (true) {
      while (before.length < target) {
        final i = before.length;
        for (final side in const ['before', 'after']) {
          if (_cancel) return null;
          progress(
            'Pair ${i + 1} of $target: replaying "$side"',
            (i * 2 + (side == 'after' ? 1 : 0)) / (target * 2),
            ProveStage.measuring,
          );
          final r = await link.replay(rec, side: side);
          if (side == 'before') {
            before.add(r.replayFrames);
          } else {
            after.add(r.replayFrames);
            afterReads += r.isAfterReads;
          }
        }
      }
      compared = proveEachScreen(
        recording: rec.trace,
        before: before,
        after: after,
        budget: budget(),
        policy: policy,
      );
      final whole = compared['']!;
      final blocking = whole.issues.any((i) => i.problem.blocking);
      final usable = before.length - whole.pairsDropped;
      if (blocking || usable >= pairs || before.length >= maxPairs) break;
      target = math.min(maxPairs, before.length + pairs - usable);
    }
    final dropped = compared['']!.pairsDropped;
    if (dropped > 0 && before.length > pairs) {
      warnings.add(
        'The replay check threw out $dropped '
        '${dropped == 1 ? 'pair' : 'pairs'} (see the notes), so '
        'JankProof ran ${before.length} pairs instead of $pairs.',
      );
    }
    if (afterReads == 0) {
      warnings.add(
        'Your app never read JankProof.isAfter during the "after" '
        'replays, so both sides ran the same code. Put the new code '
        'behind JankProof.isAfter on the screens in this scenario.',
      );
    }
    return ProveOutcome(
      results: compared,
      warnings: warnings,
      pairsRun: before.length,
    );
  }
}

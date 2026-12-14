import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:jankproof_engine/jankproof_engine.dart';

import 'link.dart';

enum ProvePhase {
  idle,
  recording,
  recorded,
  warmingUp,
  measuring,
  done,
  failed,
}

/// Record a scenario once, then replay it alternating "before" and "after"
/// (A B A B ...) in one profile build that switches on `JankProof.isAfter`,
/// and compare with the engine.
class ProveController extends ChangeNotifier {
  ProveController(
    this.link,
    this.info, {
    this.pairs = 10,
    this.warmup = const WarmupPolicy(),
    this.onBusy,
    FrameBudget Function()? budget,
  }) : _budget = budget;

  final AppLink link;
  final AppInfo info;
  int pairs;
  final WarmupPolicy warmup;

  final FrameBudget Function()? _budget;

  /// The budget verdicts are worded against: the user's pick in the
  /// header, else the app's own rate.
  FrameBudget budgetOf() => _budget?.call() ?? info.budget;

  /// Told when replays start and stop, so Live can ignore their frames.
  final void Function(bool busy)? onBusy;

  ProvePhase phase = ProvePhase.idle;
  AppRecording? recording;

  /// Plain-English reason when [phase] is [ProvePhase.failed].
  String? error;

  /// Progress text and fraction for the running phase.
  String progressText = '';
  double progress = 0;

  /// Result per screen; key `''` is the whole scenario.
  Map<String, ProveResult>? results;

  /// Things to know about the run as a whole.
  final List<String> warnings = [];

  bool _cancel = false;

  /// Why Prove can't run on this app, or null when it can.
  String? get blockedReason {
    if (!info.deepMode) {
      return 'Prove replays a recording inside your app, which needs the '
          'JankProof API: wrap your app with JankProof.wrap(...) and add '
          'JankProof.observer() to navigatorObservers, then restart it.';
    }
    if (info.buildMode == BuildMode.debug) return debugModeFinding.why;
    return null;
  }

  void setPairs(int value) {
    pairs = value;
    notifyListeners();
  }

  bool get running =>
      phase == ProvePhase.warmingUp || phase == ProvePhase.measuring;

  Future<void> startRecording() async {
    await _guard(() async {
      await link.recordStart();
      recording = null;
      results = null;
      phase = ProvePhase.recording;
    });
  }

  Future<void> stopRecording() async {
    await _guard(() async {
      recording = await link.recordStop();
      phase = ProvePhase.recorded;
    });
  }

  void cancel() {
    _cancel = true;
    progressText = 'Stopping after this replay...';
    notifyListeners();
  }

  Future<void> prove() async {
    final rec = recording;
    if (rec == null || running) return;
    _cancel = false;
    results = null;
    warnings.clear();
    onBusy?.call(true);
    try {
      await _guard(() async {
        await _warmUp(rec);
        if (_cancel) return _cancelled();
        final before = <ReplayFrames>[], after = <ReplayFrames>[];
        var afterReads = 0;
        phase = ProvePhase.measuring;
        final policy = ProvePolicy(minPairs: math.min(pairs, 6));
        // Pairs the replay check throws out (the screen dropped to 60 Hz,
        // the window was hidden) are replaced, up to half as many again.
        final maxPairs = pairs + (pairs + 1) ~/ 2;
        var target = pairs;
        Map<String, ProveResult> compared;
        while (true) {
          while (before.length < target) {
            final i = before.length;
            for (final side in const ['before', 'after']) {
              if (_cancel) return _cancelled();
              _progress(
                'Pair ${i + 1} of $target: replaying "$side"',
                (i * 2 + (side == 'after' ? 1 : 0)) / (target * 2),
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
            budget: budgetOf(),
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
        results = compared;
        phase = ProvePhase.done;
        _progress('Done', 1);
      });
    } finally {
      onBusy?.call(false);
    }
  }

  /// Replays both sides until each settles (two runs in a row agree), so
  /// cold caches and first-run compilation don't skew the first pairs.
  Future<void> _warmUp(AppRecording rec) async {
    phase = ProvePhase.warmingUp;
    final history = {'before': <double>[], 'after': <double>[]};
    var run = 0;
    while (!_cancel) {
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
        return;
      }
      final side = run.isEven ? 'before' : 'after';
      run++;
      _progress('Warming up: run $run ("$side")', 0);
      final r = await link.replay(rec, side: side);
      final m = RunMetrics.fromFrames(r.frames, budgetOf());
      history[side]!.add(m.p90Ui > m.p90Raster ? m.p90Ui : m.p90Raster);
    }
  }

  void _cancelled() {
    phase = ProvePhase.recorded;
    _progress('', 0);
  }

  void _progress(String text, double value) {
    progressText = text;
    progress = value;
    notifyListeners();
  }

  Future<void> _guard(Future<void> Function() action) async {
    error = null;
    try {
      await action();
    } on LinkFailure catch (e) {
      error = e.message;
      phase = recording == null ? ProvePhase.failed : ProvePhase.recorded;
    } catch (e) {
      error = 'Something went wrong talking to the app: $e';
      phase = recording == null ? ProvePhase.failed : ProvePhase.recorded;
    }
    notifyListeners();
  }
}

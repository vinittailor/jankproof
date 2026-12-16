import 'package:flutter/foundation.dart';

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

  ProveSession? _session;
  bool _disposed = false;

  @override
  void notifyListeners() {
    // Replies from the app can arrive after the tab was closed.
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _session?.cancel();
    super.dispose();
  }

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

  /// The app was already recording when the tab connected (the tab was
  /// reloaded mid-recording): show Stop so the user can finish it.
  void resumeRecording() {
    if (phase != ProvePhase.idle) return;
    phase = ProvePhase.recording;
    notifyListeners();
  }

  Future<void> stopRecording() async {
    await _guard(() async {
      recording = await link.recordStop();
      phase = ProvePhase.recorded;
    });
  }

  void cancel() {
    _session?.cancel();
    progressText = 'Stopping after this replay...';
    notifyListeners();
  }

  Future<void> prove() async {
    final rec = recording;
    if (rec == null || running) return;
    results = null;
    warnings.clear();
    final session = _session = ProveSession(
      link,
      pairs: pairs,
      warmup: warmup,
      budget: budgetOf,
    );
    onBusy?.call(true);
    try {
      await _guard(() async {
        phase = ProvePhase.warmingUp;
        final outcome = await session.run(
          rec,
          onProgress: (text, value, stage) {
            phase = stage == ProveStage.warmingUp
                ? ProvePhase.warmingUp
                : ProvePhase.measuring;
            _progress(text, value);
          },
        );
        if (outcome == null) return _cancelled();
        warnings.addAll(outcome.warnings);
        results = outcome.results;
        phase = ProvePhase.done;
        _progress('Done', 1);
      });
    } finally {
      _session = null;
      onBusy?.call(false);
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

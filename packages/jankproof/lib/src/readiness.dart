import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Knows whether the app is still loading something.
///
/// Replays wait until the app is ready before each gesture, so a swipe
/// never lands on a loading spinner. In the spike, 3 of 10 replays did
/// exactly that with network-like loading times; waiting fixed all of them.
///
/// Work counts as loading while it's tracked: HTTP requests through
/// `dart:io` are tracked automatically, other work with `JankProof.track`.
class Readiness {
  Readiness({this.onChange});

  /// Called with true when loading starts (nothing was loading before) and
  /// false when the last loading work ends.
  void Function(bool loading)? onChange;

  int _pending = 0;

  /// Longest a single tracked item can keep the app busy, so a request
  /// whose body nobody reads can't block replays forever.
  static const maxItemDuration = Duration(seconds: 60);

  bool get isBusy => _pending > 0;
  int get pending => _pending;

  /// Marks the start of some work. Call the returned function once when it
  /// ends; extra calls are ignored.
  void Function() begin() {
    if (_pending++ == 0) onChange?.call(true);
    var ended = false;
    late final Timer safety;
    void end() {
      if (ended) return;
      ended = true;
      safety.cancel();
      if (--_pending == 0) onChange?.call(false);
    }

    safety = Timer(maxItemDuration, end);
    return end;
  }

  /// Keeps the app busy until [work] completes. Returns [work]'s result.
  Future<T> track<T>(Future<T> work) {
    final end = begin();
    return work.whenComplete(end);
  }

  /// Waits until nothing is loading, then for the next frame so the loaded
  /// content is on screen. Returns how long it waited.
  ///
  /// Gives up after [timeout]; the caller counts that as a gesture that
  /// landed before the app was ready.
  Future<Duration> waitUntilReady({
    Duration timeout = const Duration(seconds: 15),
    Duration poll = const Duration(milliseconds: 16),
    @visibleForTesting Future<void> Function()? settle,
  }) async {
    if (!isBusy) return Duration.zero;
    final sw = Stopwatch()..start();
    while (isBusy && sw.elapsed < timeout) {
      await Future<void>.delayed(poll);
    }
    await (settle?.call() ?? SchedulerBinding.instance.endOfFrame);
    return sw.elapsed;
  }
}

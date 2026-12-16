import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

/// Finds objects created on a screen and never disposed after the screen
/// closed: controllers, notifiers, animation controllers and anything else
/// Flutter reports through [FlutterMemoryAllocations].
///
/// Flutter only reports these in Debug mode (unless the app is built with
/// `--dart-define=flutter.memory_allocations=true`), so leak cards come
/// from Debug runs. That's fine: leaks don't depend on timing.
class LeakWatcher {
  LeakWatcher({required this.currentScreen, this.onLeaks});

  /// The screen open right now.
  final Object? Function() currentScreen;

  /// Called when a closed screen left objects undisposed.
  final void Function(String screen, Map<String, int> objects)? onLeaks;

  /// How long after a screen closes before checking, so disposal during the
  /// closing animation still counts.
  static const grace = Duration(seconds: 2);

  final Map<int, _Created> _live = {};
  final Map<String, Map<String, int>> reports = {};
  bool _started = false;

  static bool get supported => kFlutterMemoryAllocationsEnabled;

  void start() {
    if (_started || !supported) return;
    _started = true;
    FlutterMemoryAllocations.instance.addListener(_onEvent);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    FlutterMemoryAllocations.instance.removeListener(_onEvent);
  }

  void _onEvent(ObjectEvent event) {
    final key = identityHashCode(event.object);
    switch (event) {
      case ObjectCreated():
        final screen = currentScreen();
        if (screen != null) {
          _live[key] = _Created(
            WeakReference(event.object),
            event.className,
            screen,
          );
        }
      case ObjectDisposed():
        _live.remove(key);
    }
  }

  /// Screens closed and waiting for their check.
  final List<(Object, String)> _pending = [];

  /// Closed screens still waiting for their check (for tests).
  @visibleForTesting
  int get pendingChecks => _pending.length;

  /// Call when [screen] (the object [currentScreen] returned for it) has
  /// closed for good. After [grace], reports what it left behind.
  ///
  /// Inside `flutter test` no timer is started, because a timer still
  /// pending when a test ends fails that test: the app's own widget tests
  /// must keep passing with `JankProof.observer()` installed. Leak checks
  /// are for running apps.
  void screenClosed(Object screen, String name) {
    if (!_started) return;
    _pending.add((screen, name));
    if (_inFlutterTest) return;
    Timer(grace, () {
      _pending.removeWhere((p) => identical(p.$1, screen));
      check(screen, name);
    });
  }

  /// Runs the checks still waiting (tests only: in an app a timer runs
  /// each one after [grace]).
  @visibleForTesting
  void checkPending() {
    final pending = List.of(_pending);
    _pending.clear();
    for (final (screen, name) in pending) {
      check(screen, name);
    }
  }

  /// Drops what was created on [screens] without reporting it, for an app
  /// reset (JankProof throws those screens away itself).
  void forget(Iterable<Object> screens) {
    final gone = screens.toList();
    if (gone.isEmpty) return;
    bool isGone(Object s) => gone.any((g) => identical(g, s));
    _live.removeWhere((_, c) => isGone(c.screen));
    _pending.removeWhere((p) => isGone(p.$1));
  }

  /// True under flutter_test's bindings (widget and integration tests).
  static bool get _inFlutterTest {
    try {
      final binding = WidgetsBinding.instance.runtimeType.toString();
      return binding.contains('TestWidgetsFlutterBinding');
    } catch (_) {
      return false; // no binding yet: not a widget test
    }
  }

  /// Reports objects created while [screen] was open and still not
  /// disposed. Public for tests.
  Map<String, int> check(Object screen, String name) {
    final counts = <String, int>{};
    _live.removeWhere((_, c) {
      if (!identical(c.screen, screen)) return false;
      counts[c.className] = (counts[c.className] ?? 0) + 1;
      return true;
    });
    if (counts.isNotEmpty) {
      final total = reports.putIfAbsent(name, () => {});
      counts.forEach((k, v) => total[k] = (total[k] ?? 0) + v);
      onLeaks?.call(name, counts);
    }
    return counts;
  }
}

class _Created {
  _Created(this.ref, this.className, this.screen);

  /// Weak, so watching an object never keeps it alive.
  final WeakReference<Object> ref;
  final String className;
  final Object screen;
}

import 'dart:async';

import 'package:flutter/foundation.dart';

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

  /// Call when [screen] (the object [currentScreen] returned for it) has
  /// closed for good. After [grace], reports what it left behind.
  void screenClosed(Object screen, String name) {
    Timer(grace, () => check(screen, name));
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

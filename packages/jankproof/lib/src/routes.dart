import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// One change of screen.
class RouteEvent {
  RouteEvent(
    this.op,
    this.route,
    this.atMicros, {
    required this.isScreen,
    this.routeObject,
    this.replacedObject,
  });

  /// The route itself (not sent to DevTools). Cleared once the event has
  /// been handled, so the log never keeps closed screens alive.
  Route<dynamic>? routeObject;

  /// For `replace`: the route that was replaced. Cleared like
  /// [routeObject].
  Route<dynamic>? replacedObject;

  /// `push`, `pop`, `replace` or `remove`.
  final String op;

  /// Name of the route that was pushed, popped, replaced in or removed.
  final String route;

  /// Timestamp of the last frame drawn before the change, on the engine's
  /// frame clock (the same clock as `FrameTiming` vsync start). Frames that
  /// start after it belong to the new screen.
  final int atMicros;

  /// False for dialogs, menus and other popups, which belong to the screen
  /// underneath them.
  final bool isScreen;

  Map<String, Object> toJson() => {'op': op, 'route': route, 'at': atMicros};
}

/// Remembers which screen was open at each moment, across all navigators.
class RouteTracker {
  RouteTracker({this.onEvent});

  /// Called for every change (the runtime posts it to DevTools).
  final void Function(RouteEvent event)? onEvent;

  /// How many recent events [log] keeps outside a recording or replay.
  static const maxLog = 500;

  /// How many screen changes are kept for labelling frames. Frames arrive
  /// within about a second of being drawn, so only the newest few matter.
  static const maxTimeline = 1000;

  final List<RouteEvent> _log = [];

  /// Events dropped from the front of [_log] so far.
  int _dropped = 0;

  /// While set, events from this [mark] on are never dropped.
  int? _hold;

  /// Recent screen changes, oldest first (at most [maxLog], unless a
  /// recording or replay holds them).
  List<RouteEvent> get log => List.unmodifiable(_log);

  /// Screen stacks per navigator, top last. Keyed by the navigator itself,
  /// so an observer created again in `build` keeps the same stack.
  final Map<Object, List<_Entry>> _stacks = {};

  /// The screen open right now (top screen of the navigator that changed
  /// last), or null before the first screen.
  String? current;

  /// The route of [current].
  Route<dynamic>? currentRoute;

  /// Starting points of each screen in frame time, for labelling frames.
  final List<(int, String?)> _timeline = [];

  /// Name used for a route in recordings and findings.
  static String nameOf(Route<dynamic> route) {
    final name = route.settings.name;
    if (name != null && name.isNotEmpty) return name;
    final type = route.runtimeType.toString();
    final generic = type.indexOf('<');
    return generic == -1 ? type : type.substring(0, generic);
  }

  static bool isScreen(Route<dynamic> route) => route is! PopupRoute;

  /// Position in the log: pass it to [since] later.
  int mark() => _dropped + _log.length;

  /// Every event logged after [mark] was taken.
  List<RouteEvent> since(int mark) =>
      _log.sublist(math.min(_log.length, math.max(0, mark - _dropped)));

  /// Keeps every event from [mark] on until called again with null.
  void hold(int? mark) {
    _hold = mark;
    _trim();
  }

  void _trim() {
    var drop = _log.length - maxLog;
    final hold = _hold;
    if (hold != null) drop = math.min(drop, hold - _dropped);
    if (drop <= 0) return;
    _log.removeRange(0, drop);
    _dropped += drop;
  }

  void _record(
    NavigatorObserver observer,
    String op,
    Route<dynamic> route,
    void Function(List<_Entry> stack) change, {
    Route<dynamic>? replaced,
  }) {
    final Object key = observer.navigator ?? observer;
    // Navigators thrown away without telling us (a closed nested
    // navigator) would otherwise keep their routes alive.
    _stacks.removeWhere(
      (k, _) => k is NavigatorState && !k.mounted && !identical(k, key),
    );
    final stack = _stacks.putIfAbsent(key, () => []);
    change(stack);
    final screens = stack.where((e) => e.isScreen);
    current = screens.isEmpty ? null : screens.last.name;
    currentRoute = screens.isEmpty ? null : screens.last.route;
    final at = _frameStamp();
    final event = RouteEvent(
      op,
      nameOf(route),
      at,
      isScreen: isScreen(route),
      routeObject: route,
      replacedObject: replaced,
    );
    _log.add(event);
    _trim();
    if (event.isScreen) _addTimeline(at, current);
    try {
      onEvent?.call(event);
    } finally {
      event
        ..routeObject = null
        ..replacedObject = null;
    }
  }

  void _addTimeline(int at, String? screen) {
    _timeline.add((at, screen));
    if (_timeline.length > maxTimeline) {
      _timeline.removeRange(0, _timeline.length - maxTimeline);
    }
  }

  /// The screen that was open when a frame starting at [vsyncMicros] was
  /// drawn.
  String? screenAt(int vsyncMicros) {
    // Binary search for the last change at or before the frame.
    var lo = 0, hi = _timeline.length - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_timeline[mid].$1 < vsyncMicros) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found == -1 ? null : _timeline[found].$2;
  }

  /// Forgets every navigator's screens, for an app reset: the old
  /// navigators are thrown away without reporting their pops. Returns the
  /// screens that were dropped.
  List<Route<dynamic>> resetStacks() {
    final dropped = [
      for (final stack in _stacks.values)
        for (final e in stack)
          if (e.isScreen) e.route,
    ];
    _stacks.clear();
    current = null;
    currentRoute = null;
    _addTimeline(_frameStamp(), null);
    return dropped;
  }

  void _forget(NavigatorObserver observer) =>
      _stacks.remove(observer.navigator ?? observer);

  static int _frameStamp() =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
}

class _Entry {
  _Entry(this.route)
    : name = RouteTracker.nameOf(route),
      isScreen = RouteTracker.isScreen(route);

  final Route<dynamic> route;
  final String name;
  final bool isScreen;
}

/// Tells JankProof which screen is open. Add one to each navigator:
/// `navigatorObservers: [JankProof.observer()]`.
///
/// Creating a new one on every `build` is fine: screens are tracked per
/// navigator, not per observer.
class JankProofObserver extends NavigatorObserver {
  JankProofObserver(this._tracker);

  final RouteTracker _tracker;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _tracker._record(this, 'push', route, (s) => s.add(_Entry(route)));
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _tracker._record(
      this,
      'pop',
      route,
      (s) => s.removeWhere((e) => identical(e.route, route)),
    );
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _tracker._record(
      this,
      'remove',
      route,
      (s) => s.removeWhere((e) => identical(e.route, route)),
    );
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute == null) return;
    _tracker._record(this, 'replace', newRoute, replaced: oldRoute, (s) {
      final i = s.indexWhere((e) => identical(e.route, oldRoute));
      if (i == -1) {
        s.add(_Entry(newRoute));
      } else {
        s[i] = _Entry(newRoute);
      }
    });
  }

  /// Called by JankProof when the app is reset and this navigator is gone.
  void detach() => _tracker._forget(this);
}

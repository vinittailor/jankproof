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
  });

  /// The route itself (not sent to DevTools).
  final Route<dynamic>? routeObject;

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

  final List<RouteEvent> log = [];

  /// Screen stacks per navigator, top last.
  final Map<NavigatorObserver, List<_Entry>> _stacks = {};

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

  void _record(
    NavigatorObserver navigator,
    String op,
    Route<dynamic> route,
    void Function(List<_Entry> stack) change,
  ) {
    final stack = _stacks.putIfAbsent(navigator, () => []);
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
    );
    log.add(event);
    if (event.isScreen) _timeline.add((at, current));
    onEvent?.call(event);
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
  /// navigators are thrown away without reporting their pops.
  void resetStacks() {
    _stacks.clear();
    current = null;
    currentRoute = null;
    _timeline.add((_frameStamp(), null));
  }

  void _forget(NavigatorObserver navigator) => _stacks.remove(navigator);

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
    _tracker._record(this, 'replace', newRoute, (s) {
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

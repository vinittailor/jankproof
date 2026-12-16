import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'routes.dart';
import 'runtime.dart';
import 'scope.dart';

/// The optional app-side API. Every member does nothing in release builds,
/// and the compiler removes the code behind it.
///
/// ```dart
/// void main() {
///   runApp(JankProof.wrap(const MyApp()));
/// }
///
/// // In MyApp:
/// MaterialApp(navigatorObservers: [JankProof.observer()], ...)
/// ```
abstract final class JankProof {
  /// Starts JankProof: frame timings, screen tracking, leak tracking (Debug
  /// only), recording and replay, and automatic HTTP loading detection
  /// unless [trackHttp] is false. [wrap] and [observer] call this for you.
  ///
  /// Only the first call counts. [observer] starts JankProof with the
  /// defaults, so to turn HTTP tracking off, call `init(trackHttp: false)`
  /// or `wrap(..., trackHttp: false)` before `runApp`.
  ///
  /// HTTP tracking wraps `HttpOverrides.global`. If your app sets its own
  /// `HttpOverrides.global`, do it before this call: setting it afterwards
  /// replaces JankProof's and tracking stops (the DevTools tab is told).
  /// On the web there is no `dart:io`, so HTTP requests are never tracked
  /// automatically; use [track].
  static void init({bool trackHttp = true}) {
    if (kReleaseMode) return;
    // init runs before runApp (inside JankProof.wrap), so the binding that
    // runApp would create doesn't exist yet.
    WidgetsFlutterBinding.ensureInitialized();
    JankProofRuntime.instance.start(trackHttp: trackHttp);
  }

  /// Wraps your app so JankProof can restart it from a clean state before
  /// every recording and replay. Without it, replays start from wherever
  /// the app happens to be.
  static Widget wrap(Widget app, {bool trackHttp = true}) {
    if (kReleaseMode) return app;
    init(trackHttp: trackHttp);
    return JankProofScope(child: app);
  }

  /// Tells JankProof which screen is open, so findings name the screen.
  /// Give each navigator its own: `navigatorObservers: [JankProof.observer()]`.
  /// Calling it inside `build` is fine: screens are tracked per navigator,
  /// so a new observer after a rebuild carries on where the old one was.
  /// Name your routes (`RouteSettings(name: ...)`, or use a router that
  /// does) to see readable screen names.
  static NavigatorObserver observer() {
    if (kReleaseMode) return NavigatorObserver();
    init();
    return JankProofObserver(JankProofRuntime.instance.routes);
  }

  /// Counts [work] as loading, so replays wait for it before the next
  /// gesture. HTTP requests through `dart:io` are counted automatically
  /// (not on the web); use this for anything else (a database query, a
  /// platform channel, a request on the web).
  static Future<T> track<T>(Future<T> work) {
    if (kReleaseMode) return work;
    return JankProofRuntime.instance.readiness.track(work);
  }

  /// True during the "after" replays of a Prove run, so one profile build
  /// can hold both versions of the code you're comparing:
  ///
  /// ```dart
  /// child: JankProof.isAfter ? const NewFeed() : const OldFeed(),
  /// ```
  ///
  /// Always false in release builds.
  static bool get isAfter {
    if (kReleaseMode) return false;
    final runtime = JankProofRuntime.instance;
    runtime.isAfterReads++;
    return runtime.isAfter;
  }
}

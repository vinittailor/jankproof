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
  /// Name your routes (`RouteSettings(name: ...)`, or use a router that
  /// does) to see readable screen names.
  static NavigatorObserver observer() {
    if (kReleaseMode) return NavigatorObserver();
    init();
    return JankProofObserver(JankProofRuntime.instance.routes);
  }

  /// Counts [work] as loading, so replays wait for it before the next
  /// gesture. HTTP requests through `dart:io` are counted automatically;
  /// use this for anything else (a database query, a platform channel).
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

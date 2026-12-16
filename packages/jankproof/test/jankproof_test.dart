import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jankproof/jankproof.dart';
import 'package:jankproof/src/frames.dart';
import 'package:jankproof/src/input.dart';
import 'package:jankproof/src/leaks.dart';
import 'package:jankproof/src/protocol.dart';
import 'package:jankproof/src/readiness.dart';
import 'package:jankproof/src/routes.dart';
import 'package:jankproof/src/runtime.dart';
import 'package:jankproof/src/scope.dart';

void main() {
  test('protocol version is set', () {
    expect(jankProofProtocolVersion, greaterThan(0));
  });

  group('JankProof API (debug/test build)', () {
    test('isAfter is off until Prove turns it on', () {
      expect(JankProof.isAfter, isFalse);
    });

    test('track returns the work result', () async {
      expect(await JankProof.track(Future.value(42)), 42);
    });
  });

  group('routes', () {
    testWidgets('logs pushes and pops and knows the open screen', (
      tester,
    ) async {
      final tracker = RouteTracker();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [JankProofObserver(tracker)],
          home: const Text('home'),
        ),
      );
      expect(tracker.current, '/');

      nav.currentState!.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/detail'),
          builder: (_) => const Text('detail'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tracker.current, '/detail');

      showDialog<void>(
        context: nav.currentContext!,
        builder: (_) => const Text('dialog'),
      );
      await tester.pumpAndSettle();
      expect(tracker.current, '/detail', reason: 'dialogs are not screens');

      nav.currentState!.pop(); // dialog
      nav.currentState!.pop(); // detail
      await tester.pumpAndSettle();
      expect(tracker.current, '/');
      expect(tracker.log.map((e) => '${e.op} ${e.route}'), [
        'push /',
        'push /detail',
        'push DialogRoute',
        'pop DialogRoute',
        'pop /detail',
      ]);
    });

    testWidgets('an observer created again on rebuild keeps the stack', (
      tester,
    ) async {
      final tracker = RouteTracker();
      final nav = GlobalKey<NavigatorState>();
      final rebuild = GlobalKey<_RebuildState>();
      await tester.pumpWidget(
        _Rebuild(
          key: rebuild,
          builder: () => MaterialApp(
            navigatorKey: nav,
            // A new observer on every build, like the README shows.
            navigatorObservers: [JankProofObserver(tracker)],
            home: const Text('home'),
          ),
        ),
      );
      rebuild.currentState!.rebuild();
      await tester.pump();
      nav.currentState!.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/detail'),
          builder: (_) => const Text('detail'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tracker.current, '/detail');
      rebuild.currentState!.rebuild();
      await tester.pump();
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expect(tracker.current, '/');
    });

    testWidgets('pushReplacement reports the replaced screen as closed', (
      tester,
    ) async {
      final runtime = JankProofRuntime()..postFrames = false;
      runtime.leaks.start();
      addTearDown(runtime.leaks.stop);
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [JankProofObserver(runtime.routes)],
          home: const Text('home'),
        ),
      );
      final leaked = Object();
      FlutterMemoryAllocations.instance.dispatchObjectCreated(
        library: 'test',
        className: 'HomeController',
        object: leaked,
      );
      unawaited(
        nav.currentState!.pushReplacement(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/next'),
            builder: (_) => const Text('next'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(runtime.routes.current, '/next');
      expect(runtime.leaks.pendingChecks, 1);
      runtime.leaks.checkPending();
      // Checked at once in the test (no grace time), so Flutter's own
      // objects for the closing screen are counted too.
      expect(runtime.leaks.reports['/'], containsPair('HomeController', 1));
      expect(
        runtime.routes.log.every(
          (e) => e.routeObject == null && e.replacedObject == null,
        ),
        isTrue,
        reason: 'the log must not keep closed screens alive',
      );
    });

    testWidgets('the log stays bounded outside recordings', (tester) async {
      final tracker = RouteTracker();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [JankProofObserver(tracker)],
          home: const Text('home'),
        ),
      );
      final held = tracker.mark();
      tracker.hold(held);
      for (var i = 0; i < RouteTracker.maxLog; i++) {
        nav.currentState!.push(
          PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => const SizedBox(),
            transitionDuration: Duration.zero,
          ),
        );
        nav.currentState!.pop();
      }
      await tester.pump();
      expect(tracker.since(held), hasLength(RouteTracker.maxLog * 2));
      tracker.hold(null);
      expect(tracker.log, hasLength(RouteTracker.maxLog));
      expect(tracker.resetStacks(), hasLength(1), reason: 'home is dropped');
    });

    test('unnamed routes are named after their type', () {
      final route = MaterialPageRoute<void>(builder: (_) => const SizedBox());
      expect(RouteTracker.nameOf(route), 'MaterialPageRoute');
    });
  });

  group('app reset', () {
    testWidgets('restart throws away all state, GlobalKeys included', (
      tester,
    ) async {
      final key = GlobalKey<_CounterState>();
      await tester.pumpWidget(JankProofScope(child: _Counter(key: key)));
      key.currentState!.increment();
      await tester.pump();
      expect(find.text('1'), findsOneWidget);

      final done = JankProofScope.current!.restart();
      await tester.pump();
      await tester.pump();
      await done;
      expect(find.text('0'), findsOneWidget);
    });
  });

  group('recording', () {
    testWidgets('records a drag as one gesture', (tester) async {
      await tester.pumpWidget(_list(ScrollController()));
      final recorder = InputRecorder()..start();
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      final inputs = recorder.stop();
      expect(inputs.first.type, InputType.down);
      expect(inputs.last.type, InputType.up);
      expect(inputs.every((e) => e.gesture == 0), isTrue);
      expect(recorder.isRecording, isFalse);
    });

    testWidgets('records mouse-wheel scrolling', (tester) async {
      await tester.pumpWidget(_list(ScrollController()));
      final recorder = InputRecorder()..start();
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(tester.getCenter(find.byType(ListView))),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      final inputs = recorder.stop();
      expect(inputs.single.type, InputType.scroll);
      expect(inputs.single.extra, const Offset(0, 120));
    });

    test('recordings survive JSON', () {
      const r = Recording(
        inputs: [
          RecordedInput(InputType.down, Duration.zero, Offset(10, 20), 0),
          RecordedInput(
            InputType.scroll,
            Duration(milliseconds: 5),
            Offset(10, 20),
            -1,
            Offset(0, 120),
          ),
        ],
        duration: Duration(seconds: 2),
        windowSize: Size(400, 800),
        screensOpened: ['/detail'],
        pops: 1,
      );
      final back = Recording.fromJson(
        jsonDecode(jsonEncode(r.toJson())) as Map<String, Object?>,
      );
      expect(back.inputs[1].extra, const Offset(0, 120));
      expect(back.duration, const Duration(seconds: 2));
      expect(back.windowSize, const Size(400, 800));
      expect(back.screensOpened, ['/detail']);
      expect(back.pops, 1);
    });

    test('a recording from another format version is refused', () {
      expect(
        () => Recording.fromJson({'version': 99}),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('replay', () {
    testWidgets('replays a drag the same way every time', (tester) async {
      final controller = ScrollController();
      await tester.pumpWidget(_list(controller));
      final recording = Recording(
        inputs: [
          const RecordedInput(
            InputType.down,
            Duration.zero,
            Offset(400, 500),
            0,
          ),
          for (var i = 1; i <= 10; i++)
            RecordedInput(
              InputType.move,
              Duration(milliseconds: 10 * i),
              Offset(400, 500 - 30.0 * i),
              0,
            ),
          const RecordedInput(
            InputType.up,
            Duration(milliseconds: 110),
            Offset(400, 200),
            0,
          ),
        ],
        duration: const Duration(milliseconds: 150),
        windowSize: const Size(800, 600),
        screensOpened: const [],
        pops: 0,
      );
      final offsets = <double>[];
      for (var run = 0; run < 2; run++) {
        controller.jumpTo(0);
        await tester.runAsync(() => Replayer().play(recording));
        offsets.add(controller.offset);
      }
      expect(offsets.first, greaterThan(200));
      expect(offsets.last, offsets.first);
    });

    testWidgets('refuses a recording made in a different window size', (
      tester,
    ) async {
      final runtime = JankProofRuntime()..postFrames = false;
      const recording = Recording(
        inputs: [],
        duration: Duration.zero,
        windowSize: Size(412, 915),
        screensOpened: [],
        pops: 0,
      );
      await expectLater(
        runtime.replay(jsonEncode(recording.toJson())),
        throwsA(
          isA<JankProofRefusal>()
              .having((e) => e.code, 'code', 'windowSize')
              .having((e) => e.message, 'message', contains('412x915')),
        ),
      );
    });

    testWidgets('refuses a damaged recording', (tester) async {
      final runtime = JankProofRuntime();
      await expectLater(
        runtime.replay('{not json'),
        throwsA(
          isA<JankProofRefusal>().having((e) => e.code, 'code', 'badRecording'),
        ),
      );
    });

    testWidgets('a reloaded tab can start recording again', (tester) async {
      final runtime = JankProofRuntime()..postFrames = false;
      runtime.isAfter = true;
      await runtime.recordStart();
      expect(runtime.isAfter, isFalse, reason: 'recordings use "before"');
      expect(runtime.info()['operation'], 'recording');
      // The tab lost track (reloaded) and asks again: not "busy".
      await runtime.recordStart();
      expect(runtime.recorder.isRecording, isTrue);
      expect(
        () => runtime.recordStop(),
        throwsA(isA<JankProofRefusal>().having((e) => e.code, 'code', 'empty')),
      );
      expect(runtime.info()['operation'], isNull);
    });

    testWidgets('a recording that gets too long says so', (tester) async {
      await tester.pumpWidget(_list(ScrollController()));
      final recorder = InputRecorder(maxInputs: 3)..start();
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      final inputs = recorder.stop();
      expect(inputs, hasLength(3));
      expect(recorder.truncated, isTrue);
    });

    testWidgets('a replay never leaves a finger down', (tester) async {
      final events = <String>[];
      await tester.pumpWidget(
        Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => events.add('down'),
          onPointerUp: (_) => events.add('up'),
          onPointerCancel: (_) => events.add('cancel'),
          child: const SizedBox.expand(),
        ),
      );
      // The recording stopped while the finger was still down.
      const recording = Recording(
        inputs: [
          RecordedInput(InputType.down, Duration.zero, Offset(100, 100), 0),
          RecordedInput(
            InputType.move,
            Duration(milliseconds: 10),
            Offset(100, 80),
            0,
          ),
        ],
        duration: Duration(milliseconds: 20),
        windowSize: Size(800, 600),
        screensOpened: [],
        pops: 0,
      );
      await tester.runAsync(() => Replayer().play(recording));
      expect(events, ['down', 'cancel']);
    });

    testWidgets('records a cancelled drag', (tester) async {
      await tester.pumpWidget(_list(ScrollController()));
      final recorder = InputRecorder()..start();
      final gesture = await tester.startGesture(const Offset(400, 300));
      await gesture.moveBy(const Offset(0, -50));
      await gesture.cancel();
      final inputs = recorder.stop();
      expect(inputs.last.type, InputType.cancel);
      expect(inputs.last.endsGesture, isTrue);
    });

    testWidgets('stop without start is refused', (tester) async {
      expect(
        () => JankProofRuntime().recordStop(),
        throwsA(isA<JankProofRefusal>()),
      );
    });
  });

  group('readiness', () {
    test('counts tracked work and ignores repeated ends', () {
      final r = Readiness();
      final end = r.begin();
      expect(r.isBusy, isTrue);
      end();
      end();
      expect(r.pending, 0);
    });

    test('reports when loading starts and when all of it ends', () {
      final changes = <bool>[];
      final r = Readiness(onChange: changes.add);
      final a = r.begin();
      final b = r.begin();
      a();
      expect(changes, [true], reason: 'still loading b');
      b();
      expect(changes, [true, false]);
    });

    test('is ready immediately when nothing loads', () async {
      expect(await Readiness().waitUntilReady(), Duration.zero);
    });

    test('waits for tracked work to finish', () async {
      final r = Readiness();
      final work = Completer<void>();
      unawaited(r.track(work.future));
      Timer(const Duration(milliseconds: 60), work.complete);
      final waited = await r.waitUntilReady(settle: () async {});
      expect(waited, greaterThanOrEqualTo(const Duration(milliseconds: 50)));
      expect(r.isBusy, isFalse);
    });

    test('a failing task still ends its busy time', () async {
      final r = Readiness();
      await expectLater(r.track(Future<void>.error('x')), throwsA('x'));
      expect(r.isBusy, isFalse);
    });
  });

  group('frames', () {
    FrameRecord f(int start) => FrameRecord(start, 1, 1, null);

    test('a window keeps only frames inside it', () async {
      final feed = FrameFeed(screenAt: (_) => null);
      final window = feed.open(100);
      feed.add([f(50), f(150), f(200)]);
      final pending = window.close(300);
      feed.add([f(250), f(300), f(350)]);
      final frames = await pending;
      expect(frames.map((x) => x.startMicros), [150, 200, 250, 300]);
    });

    test('a cancelled window stops collecting', () async {
      final feed = FrameFeed(screenAt: (_) => null);
      final window = feed.open(0);
      window.cancel();
      feed.add([f(10)]);
      expect(await window.close(5), isEmpty);
    });

    test('closing gives up waiting after the timeout', () async {
      final feed = FrameFeed(screenAt: (_) => null);
      final window = feed.open(0);
      feed.add([f(10)]);
      final frames = await window.close(
        500,
        timeout: const Duration(milliseconds: 20),
      );
      expect(frames.length, 1);
    });

    test('frame JSON matches the engine format', () {
      const record = FrameRecord(5, 1.5, 2.5, '/a');
      expect(record.toJson(), {
        'start': 5,
        'ui': 1.5,
        'raster': 2.5,
        'route': '/a',
      });
      expect(
        const FrameRecord(5, 1, 1, null).toJson().containsKey('route'),
        isFalse,
      );
    });
  });

  group('leaks', () {
    test('reports objects a closed screen never disposed', () {
      final screenA = Object(), screenB = Object();
      Object? open = screenA;
      final reported = <String, Map<String, int>>{};
      final watcher = LeakWatcher(
        currentScreen: () => open,
        onLeaks: (screen, objects) => reported[screen] = objects,
      )..start();
      addTearDown(watcher.stop);

      final leaked = Object(), disposed = Object(), other = Object();
      final allocations = FlutterMemoryAllocations.instance;
      allocations.dispatchObjectCreated(
        library: 'test',
        className: 'LeakyController',
        object: leaked,
      );
      allocations.dispatchObjectCreated(
        library: 'test',
        className: 'TidyController',
        object: disposed,
      );
      allocations.dispatchObjectDisposed(object: disposed);
      open = screenB;
      allocations.dispatchObjectCreated(
        library: 'test',
        className: 'OtherScreenThing',
        object: other,
      );

      expect(watcher.check(screenA, '/a'), {'LeakyController': 1});
      expect(reported, {
        '/a': {'LeakyController': 1},
      });
      expect(watcher.check(screenA, '/a'), isEmpty, reason: 'reported once');
    });
  });
}

Widget _list(ScrollController controller) => MaterialApp(
  home: ListView.builder(
    controller: controller,
    itemCount: 200,
    itemBuilder: (_, i) => SizedBox(height: 50, child: Text('$i')),
  ),
);

class _Counter extends StatefulWidget {
  const _Counter({super.key});

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;

  void increment() => setState(() => count++);

  @override
  Widget build(BuildContext context) =>
      Text('$count', textDirection: TextDirection.ltr);
}

class _Rebuild extends StatefulWidget {
  const _Rebuild({super.key, required this.builder});

  final Widget Function() builder;

  @override
  State<_Rebuild> createState() => _RebuildState();
}

class _RebuildState extends State<_Rebuild> {
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) => widget.builder();
}

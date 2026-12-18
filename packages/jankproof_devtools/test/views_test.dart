import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jankproof_devtools/src/live_controller.dart';
import 'package:jankproof_devtools/src/prove_controller.dart';
import 'package:jankproof_devtools/src/link.dart';
import 'package:jankproof_devtools/src/ui/tabs.dart';
import 'package:jankproof_devtools/src/ui/findings_view.dart';
import 'package:jankproof_devtools/src/ui/threads_help.dart';

import 'fake_link.dart';

void main() {
  Future<(LiveController, ProveController)> pumpTabs(
    WidgetTester tester,
    FakeLink link,
  ) async {
    final live = LiveController(link, profileInfo);
    final prove = ProveController(link, profileInfo, pairs: 6);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JankProofTabs(info: profileInfo, live: live, prove: prove),
        ),
      ),
    );
    return (live, prove);
  }

  for (final (brightness, file) in [
    (Brightness.light, 'assets/logo-light.png'),
    (Brightness.dark, 'assets/logo-dark.png'),
  ]) {
    testWidgets('The header shows the ${brightness.name} logo', (tester) async {
      final link = FakeLink();
      final live = LiveController(link, profileInfo);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: StatusBar(info: profileInfo, live: live),
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as AssetImage).assetName, file);
      expect(find.bySemanticsLabel('JankProof'), findsOneWidget);
      live.dispose();
    });
  }

  testWidgets('Live shows the chart and the per-screen table', (tester) async {
    // A desktop-sized DevTools window; 800 x 600 leaves the table off screen.
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final link = FakeLink();
    final (live, _) = await pumpTabs(tester, link);
    expect(find.textContaining('No frames yet'), findsOneWidget);
    link.framesOut.add([
      for (var i = 0; i < 60; i++)
        FrameSample(
          startMicros: i * 8333,
          uiMs: i.isEven ? 12 : 2,
          rasterMs: 2,
          route: '/feed',
        ),
    ]);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('/feed'), findsNWidgets(2)); // chart key and table
    expect(find.text('UI thread'), findsOneWidget);
    expect(find.text('Findings (1)'), findsOneWidget);
    expect(find.byType(ThreadsHelpButton), findsOneWidget); // in the legend
    expect(live.frames.length, 60);
    live.dispose(); // stops its refresh timer before the test ends
  });

  testWidgets('Prove walks through record, prove and results', (tester) async {
    final (live, prove) = await pumpTabs(tester, FakeLink());
    await tester.tap(find.text('Prove').first);
    await tester.pumpAndSettle();
    expect(find.text('Put both versions in one build'), findsOneWidget);

    await tester.tap(find.text('Record'));
    await tester.pump();
    expect(find.textContaining('Recording. Use your app now'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(find.textContaining('Recorded 4.0 s'), findsOneWidget);

    await tester.runAsync(prove.prove);
    await tester.pumpAndSettle();
    final list = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(
      find.text('Screen /'),
      200,
      scrollable: list,
    );
    expect(
      find.text('Faster'),
      findsWidgets,
    ); // screen / and the whole recording
    await tester.scrollUntilVisible(
      find.text('Screen /detail'),
      200,
      scrollable: list,
    );
    expect(find.text('No clear change'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Whole recording'),
      200,
      scrollable: list,
    );
    live.dispose();
  });

  testWidgets('Debug mode shows the warning chip', (tester) async {
    const debug = AppInfo(
      deepMode: true,
      buildMode: BuildMode.debug,
      refreshHz: 60,
    );
    final live = LiveController(FakeLink(), debug);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatusBar(info: debug, live: live),
        ),
      ),
    );
    expect(find.text('Debug mode: timings not real'), findsOneWidget);
    expect(find.textContaining('60 Hz, 16.67 ms per frame'), findsOneWidget);
    live.dispose();
  });

  testWidgets('the budget chip changes the refresh rate frames are judged at', (
    tester,
  ) async {
    final link = FakeLink();
    final (live, _) = await pumpTabs(tester, link);
    await tester.tap(find.byKey(const ValueKey('budget-chip')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('1000 ms divided by the refresh rate'),
      findsOneWidget,
    );
    await tester.tap(find.text('90 Hz: 11.11 ms per frame'));
    await tester.pumpAndSettle();
    expect(live.budget.refreshHz, 90);
    expect(
      find.textContaining('11.11 ms per frame (your pick)'),
      findsOneWidget,
    );
    live.dispose();
  });

  testWidgets('the help button explains UI, raster and slow APIs', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ThreadsHelpButton())),
    );
    expect(find.text('UI thread: your Dart code'), findsNothing);
    await tester.tap(find.byTooltip('What UI and raster mean'));
    await tester.pumpAndSettle();
    expect(find.text('UI thread: your Dart code'), findsOneWidget);
    expect(find.text('Raster thread: drawing'), findsOneWidget);
    expect(find.text('What about a slow API?'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('UI thread: your Dart code'), findsNothing);
  });

  testWidgets('a finding names its place only when the title does not', (
    tester,
  ) async {
    Finding card(String what, String where) => Finding(
      rule: 'R1',
      severity: Severity.warning,
      what: what,
      where: where,
      why: 'why',
      tryNext: 'next',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FindingCard(
                finding: card('The UI thread is too slow on /a', '/a'),
              ),
              FindingCard(
                finding: card('The UI thread is too slow', 'Whole app'),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Screen /a'), findsNothing);
    expect(find.text('Whole app'), findsOneWidget);
  });
}

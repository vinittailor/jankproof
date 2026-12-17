import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jankproof_devtools/src/ui/frame_chart.dart';
import 'package:jankproof_devtools/src/ui/palette.dart';
import 'package:jankproof_mcp/engine.dart';

void main() {
  const budget = FrameBudget.fromRefreshRate(60);

  // Frame 250 (index 249) is the only slow one, on the raster thread.
  final frames = [
    for (var i = 0; i < 400; i++)
      FrameSample(
        startMicros: i * 16667,
        uiMs: 4,
        rasterMs: i == 249 ? 30 : 5,
        route: i < 200 ? '/' : '/detail',
      ),
  ];

  const yourCode = FrameCode(
    samples: 19,
    yourCode: [
      CodeSpot(
        CodeFrame(
          name: '_slowLabel',
          library: 'package:my_app/main.dart',
          file: 'file:///C:/work/my_app/lib/main.dart',
          line: 50,
        ),
        14,
        19,
      ),
    ],
    hottest: [],
  );

  Future<FrameChartState> pump(
    WidgetTester tester, {
    Future<FrameCode> Function(FrameSample)? codeFor,
    void Function(String, String)? onCopy,
  }) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FrameChart(
              frames: frames,
              budget: budget,
              codeFor: codeFor,
              onCopy: onCopy,
            ),
          ),
        ),
      ),
    );
    return tester.state<FrameChartState>(find.byType(FrameChart));
  }

  testWidgets('follows live and shows the range', (tester) async {
    final chart = await pump(tester);
    expect(chart.followingLive, isTrue);
    expect(find.text('Frames 281 to 400 of 400 (live)'), findsOneWidget);
  });

  testWidgets('older moves back in time and Follow live returns', (
    tester,
  ) async {
    final chart = await pump(tester);
    await tester.tap(find.byTooltip('Older frames'));
    await tester.pump();
    expect(chart.followingLive, isFalse);
    expect(find.text('Frames 221 to 340 of 400'), findsOneWidget);
    await tester.tap(find.text('Follow live'));
    await tester.pump();
    expect(chart.followingLive, isTrue);
  });

  testWidgets('dragging right shows older frames', (tester) async {
    final chart = await pump(tester);
    await tester.drag(
      find.byKey(const ValueKey('frame-chart-paint')),
      const Offset(300, 0),
    );
    await tester.pump();
    expect(chart.followingLive, isFalse);
  });

  testWidgets('next over-budget frame selects it and explains it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Next over-budget frame'));
    await tester.pump();
    expect(find.byKey(const ValueKey('frame-details')), findsOneWidget);
    expect(find.textContaining('Frame 250 of 400'), findsOneWidget);
    expect(find.textContaining('screen /detail'), findsOneWidget);
    expect(find.textContaining('Over budget by 13.33 ms'), findsOneWidget);
    expect(find.textContaining('raster thread'), findsWidgets);
    expect(find.textContaining('Blur'), findsOneWidget);
  });

  testWidgets('clicking a bar selects that frame', (tester) async {
    final chart = await pump(tester);
    final paint = find.byKey(const ValueKey('frame-chart-paint'));
    final box = tester.getRect(paint);
    // The right-most slot is the newest frame.
    await tester.tapAt(Offset(box.right - 2, box.center.dy));
    await tester.pump();
    expect(chart.selected?.startMicros, frames.last.startMicros);
    expect(find.textContaining('Within budget'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    expect(find.byKey(const ValueKey('frame-details')), findsNothing);
  });

  testWidgets('zoom changes how many frames are shown', (tester) async {
    final chart = await pump(tester);
    await tester.tap(find.byTooltip('Zoom out (more frames)'));
    await tester.pump();
    expect(chart.span, 240);
    await tester.tap(find.byTooltip('Zoom in (fewer frames)'));
    await tester.pump();
    expect(chart.span, 120);
  });

  testWidgets('the mouse wheel over the chart moves through time', (
    tester,
  ) async {
    final chart = await pump(tester);
    final center = tester.getCenter(
      find.byKey(const ValueKey('frame-chart-paint')),
    );
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -300)));
    await tester.pump();
    expect(chart.followingLive, isFalse);
    expect(find.textContaining('of 400'), findsOneWidget);
  });

  testWidgets('the scrollbar moves to where it is clicked', (tester) async {
    final chart = await pump(tester);
    final bar = tester.getRect(
      find.byKey(const ValueKey('frame-chart-scrollbar')),
    );
    await tester.tapAt(Offset(bar.left + 4, bar.center.dy));
    await tester.pump();
    expect(chart.followingLive, isFalse);
    expect(find.text('Frames 1 to 120 of 400'), findsOneWidget);
  });

  testWidgets('a selected frame shows where in your code it spent time', (
    tester,
  ) async {
    final asked = <FrameSample>[];
    String? copied;
    await pump(
      tester,
      codeFor: (f) async {
        asked.add(f);
        return yourCode;
      },
      onCopy: (text, _) => copied = text,
    );
    await tester.tap(find.byTooltip('Next over-budget frame'));
    await tester.pump();
    await tester.pump();
    expect(asked.single.startMicros, frames[249].startMicros);
    expect(find.text('Where in your code (UI thread)'), findsOneWidget);
    expect(
      find.textContaining('_slowLabel   lib/main.dart:50'),
      findsOneWidget,
    );
    expect(find.text('74%'), findsOneWidget);

    await tester.tap(find.text('Copy for AI'));
    await tester.pump();
    expect(
      copied,
      contains('function starts at C:/work/my_app/lib/main.dart:50'),
    );
    expect(copied, contains('JankProof.isAfter'));
  });

  testWidgets('says so when the VM has no samples left', (tester) async {
    await pump(tester, codeFor: (_) async => FrameCode.empty);
    await tester.tap(find.byTooltip('Next over-budget frame'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No CPU samples are left'), findsOneWidget);
  });

  testWidgets('a stutter is as long as its slow frames took', (tester) async {
    final slow = [
      for (final ui in [4.0, 26.0, 95.0, 4.0])
        FrameSample(startMicros: (ui * 1000).round(), uiMs: ui, rasterMs: 2),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FrameDetails(
              frames: slow,
              index: 1,
              budget: budget,
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('Part of 2 over-budget frames'), findsOneWidget);
    expect(find.textContaining('a stutter of about 121 ms'), findsOneWidget);
  });

  test('each screen keeps one colour, in the order screens first appear', () {
    const palette = JankPalette.dark;
    final colors = screenColors(frames, palette);
    expect(colors['/'], palette.screens[0]);
    expect(colors['/detail'], palette.screens[1]);
    // The same colours when only /detail frames are on screen.
    expect(screenColors(frames.sublist(300), palette), {
      '/detail': palette.screens[0],
    });
    expect(colors.length, 2);
  });

  testWidgets('the key names the screens in view', (tester) async {
    final chart = await pump(tester);
    // Following live: only /detail frames are in view.
    expect(find.text('/detail'), findsOneWidget);
    expect(find.text('/'), findsNothing);
    chart.pan(-200);
    await tester.pump();
    expect(find.text('/'), findsOneWidget);
  });

  test('time labels get more digits rather than repeat', () {
    expect(axisLabels([0, 1.0, 2.0]), ['0.0 s', '1.0 s', '2.0 s']);
    expect(axisLabels([9.58, 9.64, 9.7]), ['9.58 s', '9.64 s', '9.70 s']);
  });
}

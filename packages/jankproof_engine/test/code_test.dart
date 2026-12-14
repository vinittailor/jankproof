import 'package:jankproof_engine/jankproof_engine.dart';
import 'package:test/test.dart';

void main() {
  const slow = CodeFrame(
    name: '_slowLabel',
    library: 'package:my_app/main.dart',
    file: 'file:///C:/work/my_app/lib/main.dart',
    line: 50,
  );
  const builder = CodeFrame(
    name: 'HomePage.build.<closure>',
    library: 'package:my_app/main.dart',
    file: 'file:///C:/work/my_app/lib/main.dart',
    line: 33,
  );
  const layout = CodeFrame(
    name: 'RenderViewport.performLayout',
    library: 'package:flutter/src/rendering/viewport.dart',
    file: 'file:///C:/flutter/packages/flutter/lib/src/rendering/viewport.dart',
    line: 1543,
  );
  const drawFrame = CodeFrame(name: '_drawFrame', library: 'dart:ui');

  // What the phone showed: 14 of 19 samples inside _slowLabel, called from
  // the list's item builder, under Flutter's layout.
  final stacks = [
    for (var i = 0; i < 14; i++) [slow, builder, layout, drawFrame],
    for (var i = 0; i < 5; i++) [layout, drawFrame],
  ];

  test('finds your own functions, the one doing the work first', () {
    final code = attributeCpu(stacks, appPackage: 'my_app');
    expect(code.samples, 19);
    expect(code.yourCode.map((s) => s.frame.name), [
      '_slowLabel',
      'HomePage.build.<closure>',
    ]);
    expect(code.yourCode.first.samples, 14);
    expect(code.yourCode.first.sharePct.round(), 74);
    expect(code.hottest.first.frame.name, '_slowLabel');
  });

  test('framework-only time has no code of yours', () {
    final code = attributeCpu(stacks.sublist(14), appPackage: 'my_app');
    expect(code.yourCode, isEmpty);
    expect(code.hottest.single.frame.name, 'RenderViewport.performLayout');
  });

  test('a recursive function counts once per sample', () {
    final code = attributeCpu([
      [slow, slow, slow, drawFrame],
    ], appPackage: 'my_app');
    expect(code.yourCode.single.samples, 1);
  });

  test('locations are short for reading and full for copying', () {
    expect(slow.shortLocation, 'lib/main.dart:50');
    expect(slow.fullLocation, 'C:/work/my_app/lib/main.dart:50');
    const unix = CodeFrame(
      name: 'f',
      library: 'package:a/a.dart',
      file: 'file:///home/me/a/lib/src/a.dart',
      line: 3,
    );
    expect(unix.shortLocation, 'lib/src/a.dart:3');
    expect(unix.fullLocation, '/home/me/a/lib/src/a.dart:3');
    expect(drawFrame.shortLocation, 'dart:ui');
  });

  test('the AI prompt has the numbers, the code and how to prove it', () {
    final text = framePrompt(
      frame: const FrameSample(
        startMicros: 0,
        uiMs: 20.4,
        rasterMs: 3.3,
        route: '/',
      ),
      budget: const FrameBudget.fromRefreshRate(60),
      code: attributeCpu(stacks, appPackage: 'my_app'),
      device: 'vivo V2135',
    );
    expect(text, contains('on vivo V2135'));
    expect(text, contains('over budget by 3.73 ms'));
    expect(
      text,
      contains(
        '_slowLabel (function starts at C:/work/my_app/lib/main.dart:50)',
      ),
    );
    expect(text, contains('14 of 19 samples (74%)'));
    expect(text, contains('JankProof.isAfter'));
    expect(text, isNot(contains('\u2014')), reason: 'no em dashes');
  });
}

// The app developer's view: their own widget tests must keep passing with
// JankProof installed the way the README shows.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jankproof/jankproof.dart';

class _App extends StatefulWidget {
  const _App();

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  int _builds = 0;

  @override
  Widget build(BuildContext context) => MaterialApp(
    // Inside build, as in the README: a new observer on every rebuild.
    navigatorObservers: [JankProof.observer()],
    home: Builder(
      builder: (context) => Column(
        children: [
          Text('builds $_builds'),
          TextButton(
            onPressed: () => setState(() => _builds++),
            child: const Text('rebuild'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                settings: const RouteSettings(name: '/detail'),
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('back'),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets('push, pop and end quickly: no timer left pending', (
    tester,
  ) async {
    await tester.pumpWidget(const _App());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('back'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    // The test ends here. Before the fix, the leak check's 2 s timer was
    // still pending and flutter_test failed the test.
  });

  testWidgets('a rebuilt app keeps its screens', (tester) async {
    await tester.pumpWidget(const _App());
    await tester.tap(find.text('rebuild'));
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('back'));
    await tester.pumpAndSettle();
    expect(find.text('builds 1'), findsOneWidget);
  });
}

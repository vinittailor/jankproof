import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:jankproof/jankproof.dart';

/// JankProof example app. Later in Phase 2 it gets deliberately janky
/// screens (heavy build, heavy raster, a leaked controller, slow loading).
void main() => runApp(JankProof.wrap(const ExampleApp()));

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'JankProof example',
      navigatorObservers: [JankProof.observer()],
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('JankProof example')),
      body: ListView.builder(
        itemCount: 200,
        itemBuilder: (context, i) => ListTile(
          // A/B demo for Prove: "before" rows waste
          // about 8 ms each when built (a fling misses the 60 Hz budget),
          // "after" rows don't.
          title: Text(JankProof.isAfter ? 'Row $i' : _slowLabel(i)),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/detail'),
              builder: (_) => DetailPage(item: i),
            ),
          ),
        ),
      ),
    );
  }
}

String _slowLabel(int i) {
  final sw = Stopwatch()..start();
  var x = 0;
  while (sw.elapsedMicroseconds < 8000) {
    x = (x * 31 + i) & 0xffff;
  }
  return x < 0 ? '' : 'Row $i';
}

/// Loads for a random time, like a network call, so replays have to wait
/// until it's ready.
class DetailPage extends StatefulWidget {
  const DetailPage({super.key, required this.item});

  final int item;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  static final _random = Random();
  List<String>? _lines;

  @override
  void initState() {
    super.initState();
    final delay = Duration(milliseconds: 300 + _random.nextInt(1300));
    JankProof.track(Future<void>.delayed(delay)).then((_) {
      if (mounted) {
        setState(() {
          _lines = [
            for (var i = 0; i < 100; i++) 'Row ${widget.item}, line $i',
          ];
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    return Scaffold(
      appBar: AppBar(title: Text('Row ${widget.item}')),
      body: lines == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                for (final l in lines)
                  // A/B demo for the raster thread: "before" rows are
                  // blurred (costly to draw on a phone GPU), "after" rows
                  // aren't.
                  JankProof.isAfter
                      ? ListTile(title: Text(l))
                      : ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: 1.5,
                            sigmaY: 1.5,
                          ),
                          child: ListTile(title: Text(l)),
                        ),
              ],
            ),
    );
  }
}

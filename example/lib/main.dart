import 'package:flutter/material.dart';

/// JankProof example app. Phase 2 adds deliberately janky screens
/// (heavy build, heavy raster, a leaked controller, slow loading).
void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'JankProof example',
      home: Scaffold(
        appBar: AppBar(title: const Text('JankProof example')),
        body: ListView.builder(
          itemCount: 200,
          itemBuilder: (context, i) => ListTile(title: Text('Row $i')),
        ),
      ),
    );
  }
}

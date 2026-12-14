# Example

Add JankProof to `main()` and your navigator, then run in profile mode and open the **jankproof** tab in DevTools.

```dart
import 'package:flutter/material.dart';
import 'package:jankproof/jankproof.dart';

void main() {
  runApp(JankProof.wrap(const MyApp()));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorObservers: [JankProof.observer()],
      home: const FeedPage(),
    );
  }
}

class FeedPage extends StatelessWidget {
  const FeedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView.builder(
        itemCount: 500,
        // Prove compares both versions in one profile build.
        itemBuilder: (context, i) =>
            JankProof.isAfter ? FastRow(index: i) : SlowRow(index: i),
      ),
    );
  }
}
```

A complete app with a slow list and a slow detail screen is in the repository's [`example/`](https://github.com/vinittailor/jankproof/tree/main/example) folder.

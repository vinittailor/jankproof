# JankProof

![JankProof: find Flutter jank, prove your fix worked](https://raw.githubusercontent.com/vinittailor/jankproof/main/docs/images/jankproof-banner.png)

[![pub package](https://img.shields.io/pub/v/jankproof.svg)](https://pub.dev/packages/jankproof)
[![CI](https://github.com/vinittailor/jankproof/actions/workflows/ci.yaml/badge.svg)](https://github.com/vinittailor/jankproof/actions/workflows/ci.yaml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/vinittailor/jankproof/blob/main/LICENSE)

Find jank in your Flutter app, see which code causes it, and prove your fix worked. JankProof adds a tab to Flutter DevTools.

- **Live:** every frame against your display's budget. Click a slow frame to see the functions of your app that ran during it, with file and line.
- **Findings:** plain-English cards: what is slow, where, why, and what to try.
- **Prove:** record an interaction once. JankProof replays it with your old and your new code, alternating, and tells you per screen whether the change is really faster.

![The Live view: a frame chart with slow frames in red, and the details of one slow frame](https://raw.githubusercontent.com/vinittailor/jankproof/main/packages/jankproof/screenshots/live.png)

![The Findings view: cards that say what is slow, where, why and what to try](https://raw.githubusercontent.com/vinittailor/jankproof/main/packages/jankproof/screenshots/findings.png)

## Install

```yaml
dependencies:
  jankproof: ^0.1.0
```

```dart
import 'package:jankproof/jankproof.dart';

void main() {
  runApp(JankProof.wrap(const MyApp()));
}

// In your MaterialApp (or each Navigator):
MaterialApp(
  navigatorObservers: [JankProof.observer()],
  // ...
);
```

Run in profile mode, where timings are real, and open the **jankproof** tab in DevTools:

```
flutter run --profile
```

`JankProof.wrap` lets Prove restart the app from a clean state before every replay. `JankProof.observer()` gives screens their names. Name your routes (`RouteSettings(name: '/feed')`, or a router that names them) to see readable names.

## Prove a fix

Keep both versions of the code in one build and let `JankProof.isAfter` pick:

```dart
itemBuilder: (context, i) =>
    JankProof.isAfter ? FastRow(index: i) : SlowRow(index: i),
```

In the **Prove** tab: **Record** the interaction (scroll the feed, open the screen), then **Prove**. JankProof warms up, replays "before" and "after" in pairs, checks every replay matched the recording, and gives a verdict such as:

> Frames are 46% faster (p90 UI time from 11.86 ms to 6.85 ms). Based on 10 before/after pairs: 10 faster, 0 slower.

![A Prove result: the fix made the list's slowest frames 96% faster, 10 of 10 pairs](https://raw.githubusercontent.com/vinittailor/jankproof/main/packages/jankproof/screenshots/prove.png)

Once a fix is proven, delete the switch and keep the new code.

Replays wait for loading to finish before the next touch. HTTP requests through `dart:io` are detected automatically; wrap anything else in `JankProof.track(future)`.

### Why at least 6 pairs?

Each pair comes out "faster" or "slower". If your change did nothing, each pair would still land one way or the other by chance, like a coin toss. JankProof only counts a result when that much agreement would happen by luck less than 5% of the time (a two-sided sign test, p < 0.05). Below 6 pairs, even a perfect result can't get there:

| Pairs, all agreeing | Chance of that by luck |
| :--- | :--- |
| 3 | 25% (1 in 4) |
| 4 | 12.5% (1 in 8) |
| 5 | 6.25% (1 in 16) |
| 6 | 3.1% (1 in 32) |
| 10 | 0.2% (1 in 512) |

With 6 pairs, every pair has to agree. With 10, one pair may disagree and the result still counts. A change also has to be at least 3% to count.

Prove takes longer with more pairs and with a longer recording, so record only the part you want to fix: a 5-second recording is much quicker to prove than a 15-second one.

## With an AI assistant

[`jankproof_mcp`](https://pub.dev/packages/jankproof_mcp) lets Claude Code, Cursor, VS Code Copilot and other MCP clients run the same steps: find the slow code, change it behind `JankProof.isAfter`, and prove the result. Each frame in the tab also has a **Copy for AI** button that copies the measurements and code locations as a ready-made request.

## What it costs your app

Nothing in release builds. Every part of JankProof checks `kReleaseMode` and is removed by the compiler; `JankProof.isAfter` is always false there. The DevTools tab runs in DevTools, not in your app.

## Requirements

- Flutter 3.41 or newer.
- Profile mode for timings and Prove. Debug mode shows leak findings and a reminder to switch, because debug timings are not representative.
- An emulator works for trying it out; measure on a real device before trusting numbers.

## Limits

- The file and line shown for a slow frame are where each function starts: CPU samples tell which function ran, not which line inside it.
- Raster-thread (drawing) time has no line of Dart code. JankProof says so and lists the usual causes (blur, opacity, clips, shadows, large images).
- Flutter reports the display rate the app runs at now, not every rate the screen supports. Use the budget picker in the tab header to judge frames at another rate.

## More

- [Repository and issues](https://github.com/vinittailor/jankproof)
- [Changelog](https://pub.dev/packages/jankproof/changelog)

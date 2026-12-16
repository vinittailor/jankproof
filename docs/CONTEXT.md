# Project context: JankProof

*Last updated: 2026-12-16. Full state of the project. HANDOFF has the short version; DECISIONS has the reasons.*

## 1. One-line pitch

A tab inside Flutter DevTools that shows where your app stutters, explains why in plain English, and proves whether your fix worked.

## 2. The problem

- Flutter developers, especially those with 0–3 years' experience, open DevTools' Performance view, see flame charts and raw timelines, and close it.
- They fix stutter by guessing: change code, scroll by hand, "feels smoother", ship. Hand scrolling is different every time, so there's no way to prove a fix worked.
- AI coding assistants now write a lot of Flutter code, and nothing verifies whether that code slows the app down.

## 3. The product (target shape)

Three views in one DevTools tab:

1. **Live.** Frame chart (UI thread vs GPU/raster thread against the budget line), colored bands for the open screen, a per-screen table (janky %, slowest frame, main cause), and a "Record this as a scenario" button.
2. **Findings.** Cards with What / Where / Why / Fix and severity. Includes the **layer test**: toggle opacity / clip / physical-shape layers off for a few seconds and measure the raster change, which turns a likely cause into a proven one. Also leak cards (disposables never disposed after their screen closed).
3. **Prove.** Replay a recorded scenario N times before and after a code change, compare p50/p90 with a replay check, and give a verdict, for example: "Frames 9% faster but still 0.08 ms over budget; users won't notice yet."

The same engine also powers:
- an **MCP server and CLI** (`jankproof_mcp`, shipped 2026-12-14) so AI agents can find the slow code, change it behind `JankProof.isAfter` and prove the result, and
- later, a **CI check** ("Checkout scroll got 15% slower in this PR") built on that CLI.

Not in scope: production monitoring (that's Sentry's space; a possible later integration), automatic code fixes, numbers from Debug mode.

### Data the user sees
Build mode, refresh rate and budget; per-frame UI vs raster times; per-screen summary; finding cards; layer test results; leaked objects per screen; before/after comparison with a replay check.

### Who it helps
1. A developer fixing a stutter: names the screen and cause, proves the fix.
2. A team guarding performance: scenarios become CI checks (later).
3. An AI agent: a numbers-backed yes/no after each change (through `jankproof_mcp`).

## 4. Architecture (built)

Pub workspace monorepo:
```
JankProof/
  packages/jankproof/            published; app-side hooks in lib/ (stripped in release via kReleaseMode)
    extension/devtools/          config.yaml + compiled web build (devtools_extensions build_and_copy)
  packages/jankproof_devtools/   Flutter Web DevTools UI
  packages/jankproof_mcp/        published: engine (rules, statistics, verdicts) + VM link + MCP server/CLI, pure Dart; the tab compiles the engine in
  example/                       demo app with a deliberately slow list and a slow detail screen (test target)
  ai/                            Claude Code skill and instructions snippet for people using JankProof with an assistant
```
- **Zero-config mode** (`dev_dependencies`): `Flutter.Frame` events over the VM service give frame timings with no code changes.
- **Deep mode** (`dependencies`): `runApp(JankProof.wrap(MyApp()))` plus `navigatorObservers: [JankProof.observer()]` adds screen names, clean restarts before each replay, record/replay with loading detection (HTTP automatic, `JankProof.track` for other work), the `JankProof.isAfter` A/B switch, and leak tracking (via `FlutterMemoryAllocations`, Debug only).
- App to tab protocol (`packages/jankproof/lib/src/protocol.dart`, version 1): events `jankproof.frames`, `jankproof.route`, `jankproof.leaks`; service extensions `ext.jankproof.info`, `recordStart`, `recordStop`, `replay`, `leaks`. The published package has no dependencies besides Flutter and sends plain JSON; the tab parses it with the engine.
- Budget from the device refresh rate (`_flutter.getDisplayRefreshRate`), never hard-coded 60/120 Hz.
- Handle hot restart (new isolate) and nested navigators (one observer each). Screen changes are stamped with the engine's frame timestamp (`currentSystemFrameTimeStamp`), the same clock as `FrameTiming`, verified on Windows 2026-12-06. Flutter Web targets are out of scope for v0.1.

## 5. v0.1 scope

In: build-mode header and Debug guard; frame chart with screen bands; per-screen table; rules R1 UI-bound, R2 raster-bound, R3 both, R4 sustained jank, R5 transition jank, R6 debug guard; leak cards; record/replay with before/after verdict and replay check; CPU-sample attribution per frame ("Where in your code", moved forward from v0.2); MCP server and CLI for AI assistants (`jankproof_mcp`, moved forward).
Still to do: the layer test (planned for v0.1; the maintainer decides whether the first release waits for it).
Deferred: rebuild counts (v0.2), heap growth and not-GC'd leaks (v0.3), CI check with a baseline branch (later), Sentry import (later).

## 6. Competitive research (2026-12-05)

- **DevTools itself:** Frame Analysis hints for one selected janky frame; rebuild counts and "Rebuild Stats" since DevTools 2.36. https://docs.flutter.dev/tools/devtools/performance
- **sleuth** 1.0.0: in-app overlay, 21 detectors, per-route sessions, fix hints, optional CPU attribution, AI chat; the most adopted (706 downloads). No object-leak tracking. https://pub.dev/packages/sleuth
- **dev_tools_light** 0.1.1: in-app, leaks with retaining paths, CPU attribution. https://pub.dev/packages/dev_tools_light
- **frame_insights** 0.1.0: in-app HUD and chart, route observer. https://pub.dev/packages/frame_insights
- **jank_scout** 0.0.3: terminal logs, per route, templated advice. https://pub.dev/packages/jank_scout
- **frameguard** 0.6.0: CLI and CI budgets with statistics, hand-written scenarios; a DevTools extension on its roadmap (a potential competitor). https://pub.dev/packages/frameguard
- **Gesture recorders** (gesture_recorder, flutter_user_recorder): record and replay, no performance measurement.
- **MCP profilers** (flutter_profile_mcp, flutter_agent_lens): let an agent look at jank; none proves a change. The official Dart MCP server has no profiling tools.
- **Sentry**: slow and frozen frames per span from the native layer, without the Flutter-side cause. https://docs.sentry.io/platforms/dart/guides/flutter/integrations/slow-and-frozen-frames-instrumentation/

**Our gap:** among the tools above (checked 2026-12-05), we found none that combines exact replay, a paired before/after comparison and a cause explanation inside DevTools. "Plain-English jank explainer" on its own is already crowded.

## 7. Upstream to official DevTools (Stage 2)

Worth trying later, not something the plan depends on. A before/after comparison and the layer test fit the existing Performance page. Prepare by keeping the engine in plain Dart and collecting real usage evidence, then open an issue on `flutter/devtools` linking the package.

## 8. Risks

- Replays can diverge (network, random data, async loading). Mitigation: the replay check, and refusing to give a verdict.
- Recordings belong to one device and one screen size.
- Text input and system dialogs are hard to replay; v0.1 covers scroll, tap and navigation.
- Raster detection is validated on one real Android phone (2026-12-14); more devices are still to test.

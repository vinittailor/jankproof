# Roadmap: JankProof

*Last updated: 2026-12-05. The plan from today to the finished product. Product details: `CONTEXT.md`. Reasons: `DECISIONS.md`. Current position: `HANDOFF.md`.*

## The end product

A Flutter DevTools tab, installed with one line in `pubspec.yaml`, that:

1. **Shows** where the app stutters: frame chart (UI thread vs GPU thread vs budget), per-screen table.
2. **Explains** why in plain English: finding cards (What / Where / Why / Fix), a layer test that proves raster causes, leak cards.
3. **Proves** whether a fix worked: record an interaction once, replay it exactly N times before and after a change, and give a statistical verdict with a replay check.

The same engine then runs in **CI** (a CLI that fails a pull request when a scenario gets slower) and for **AI agents** (an MCP tool so an agent can prove its change didn't regress performance).

What makes it different: exact replay + before/after statistics + explained cause, inside DevTools, zero setup. Nobody else combines these (research in `CONTEXT.md` section 6).

## Phases

Each phase has an exit test: don't move on until it passes.

### Phase 0: Feasibility spike (DONE 2026-12-06)
Throwaway prototype in `C:\Vicky\Projects\perf_replay_spike\` (results moved to `docs/SPIKE_RESULTS.md`).
- [x] Day 1: scripted replay on Windows is consistent; a 10% change is detected.
- [x] Manual recording by a human, replayed 10 times (replay timing exact; laptop drift found).
- [x] Alternating before/after runs detect a 10% fix under simulated drift (10/10 pairs).
- [x] Navigation (tap to open a page) and async data-loading scenarios (needs "wait until ready"), on Windows and the Android emulator.
- [moved] Automatic warm-up until runs agree; outlier flagging: built in the Phase 2 engine instead.
- [x] Android emulator: replay works through Android touch input; profile mode allowed.

**Exit test:** replays of a human recording, including navigation, stay within ~5% on frame count and p90. Otherwise rethink or drop the idea.

### Phase 1: Real repo (DONE 2026-12-06)
- Name chosen 2026-12-06: **JankProof** (`jankproof`). The real-phone test happens last, just before publishing.
- Create `C:\Vicky\Projects\JankProof\` as a pub workspace: published package, extension package, example app with deliberately bad screens. Git repo (the user commits and pushes).
- [x] Created 2026-12-06: workspace, package, placeholder tab (validated), example app, docs moved from the spike.

**Exit test:** the empty extension tab shows up in DevTools for the example app. **Passed 2026-12-06** (owner confirmed: "jankproof" tab, "Connected to your app").

### Phase 2: v0.1 on pub.dev (the first public release) (IN PROGRESS)
1. [x] Plain-Dart engine with unit tests: statistics, paired comparison, automatic warm-up, outlier flags, replay check, rules R1–R6, verdict wording. Done 2026-12-06 in `packages/jankproof_engine` (53 tests).
2. [x] App-side package: frame timings, `NavigatorObserver`, record/replay, leak tracking via `FlutterMemoryAllocations`, all stripped in release builds. Done 2026-12-06 (28 tests; verified end to end on Windows; release build checked).
3. DevTools tab: **Live** view, **Findings** view (including the layer test), **Prove** view. Live, Findings and Prove done 2026-12-06 (Prove verified end to end on Windows); layer test still to do.
4. Debug-mode guard, refresh-rate budget, hot-restart handling, emulator warning, "app not visible / no frames" error.
5. README, example app, pub.dev score check.
6. **Pre-publish gate (owner's choice: done last):** re-check that `jankproof` is still free on pub.dev; validate on at least one real Android phone (raster detection); `dart pub publish --dry-run`.

**Exit test:** a developer new to the tool finds and proves a fix on the example app in under 10 minutes, on a real phone.

### Phase 3: Launch and listen
- Blog post and demo video (in `marketing\projects\jankproof\`), Reddit r/FlutterDev, Flutter community channels.
- Collect real feedback; fix the top issues as v0.1.x.

**Exit test:** real users outside our machines have used it; we know their top 3 complaints.

### Phase 4: v0.2, deeper "why"
- CPU-sample attribution per janky frame ("which of your functions").
- Rebuild counts per frame (debug mode).
- Rules tuned with real-user data.

### Phase 5: v0.3, CI and memory
- CLI: `dart run jankproof prove <scenario> --baseline main`, exit codes, GitHub Action.
- Heap growth per screen; "disposed but never garbage-collected" leaks.

### Phase 6: AI agents
- MCP tool `prove_performance(scenario)` that returns a verdict with numbers. Ties into the "safer AI-assisted coding" story shared with TraceCloak.

### Phase 7: Upstream to official Flutter DevTools
- With real usage evidence, open an issue on `flutter/devtools` proposing before/after comparison and the layer test for the Performance page. A bonus, not something the plan depends on.

### Later ideas (not committed)
- Import Sentry slow-screen data as scenarios.
- Sharing scenarios across devices and screen sizes.
- Text input and system-dialog replay.

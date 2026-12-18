# Roadmap: JankProof

*Last updated: 2026-12-17. The plan from today to the finished product. Product details: `CONTEXT.md`. Reasons: `DECISIONS.md`. Current position: `HANDOFF.md`.*

## The end product

A Flutter DevTools tab, installed with one line in `pubspec.yaml`, that:

1. **Shows** where the app stutters: frame chart (UI thread vs GPU thread vs budget), per-screen table.
2. **Explains** why in plain English: finding cards (What / Where / Why / Fix), a layer test that proves raster causes, leak cards.
3. **Proves** whether a fix worked: record an interaction once, replay it exactly N times before and after a change, and give a statistical verdict with a replay check.

The same engine also runs for **AI agents** (shipped: the `jankproof_mcp` MCP server and CLI, so an agent can find slow code and prove its change) and later in **CI** (a check that fails a pull request when a scenario gets slower).

What makes it different: exact replay, paired before/after statistics and an explained cause, inside DevTools. In our research of December 2026 (`CONTEXT.md` section 6) we found no other Flutter tool that does all three.

## Phases

Each phase has an exit test: don't move on until it passes.

### Phase 0: Feasibility spike (DONE 2026-12-06)
Throwaway prototype, kept outside this repository (results in `docs/SPIKE_RESULTS.md`).
- [x] Day 1: scripted replay on Windows is consistent; a 10% change is detected.
- [x] Manual recording by a human, replayed 10 times (replay timing exact; machine drift found).
- [x] Alternating before/after runs detect a 10% fix under simulated drift (10/10 pairs).
- [x] Navigation (tap to open a page) and async data-loading scenarios (needs "wait until ready"), on Windows and the Android emulator.
- [moved] Automatic warm-up until runs agree; outlier flagging: built in the Phase 2 engine instead.
- [x] Android emulator: replay works through Android touch input; profile mode allowed.

**Exit test:** replays of a human recording, including navigation, stay within ~5% on frame count and p90. Otherwise rethink or drop the idea.

### Phase 1: Real repo (DONE 2026-12-06)
- Name chosen 2026-12-06: **JankProof** (`jankproof`). The real-phone test happens last, just before publishing.
- Create the `JankProof` repository as a pub workspace: published package, extension package, example app with deliberately bad screens. Git repo.
- [x] Created 2026-12-06: workspace, package, placeholder tab (validated), example app, docs moved from the spike.

**Exit test:** the empty extension tab shows up in DevTools for the example app. **Passed 2026-12-06** (maintainer confirmed: "jankproof" tab, "Connected to your app").

### Phase 2: v0.1 on pub.dev (the first public release) (PUBLISHED 2026-12-17; exit test still to run)
1. [x] Plain-Dart engine with unit tests: statistics, paired comparison, automatic warm-up, outlier flags, replay check, rules R1–R6, verdict wording. Done 2026-12-06; now in `packages/jankproof_mcp/lib/src/engine/`.
2. [x] App-side package: frame timings, `NavigatorObserver`, record/replay, leak tracking via `FlutterMemoryAllocations`, all stripped in release builds. Done 2026-12-06 (28 tests; verified end to end on Windows; release build checked).
3. DevTools tab: **Live** view, **Findings** view (including the layer test), **Prove** view. Live, Findings and Prove done 2026-12-06 (Prove verified end to end on Windows and on a real Android phone 2026-12-14); layer test still to do.
4. Debug-mode guard, refresh-rate budget, hot-restart handling, emulator warning, "app not visible / no frames" error.
5. README, example app, pub.dev score check. READMEs, logo and example guide done 2026-12-16.
6. **Pre-publish gate (done last):** re-check that `jankproof` and `jankproof_mcp` are still free on pub.dev; [x] validate on at least one real Android phone (raster detection, passed 2026-12-14); `dart pub publish --dry-run` (runs in CI).

**Exit test:** a developer new to the tool finds and proves a fix on the example app in under 10 minutes, on a real phone.

### Phase 3: Launch and listen
- Blog post and demo video, Reddit r/FlutterDev, Flutter community channels.
- Collect real feedback; fix the top issues as v0.1.x.

**Exit test:** real users outside our machines have used it; we know their top 3 complaints.

### Phase 4: v0.2, deeper "why"
- [x] CPU-sample attribution per janky frame ("which of your functions"): shipped early, in v0.1 (2026-12-14).
- Rebuild counts per frame (debug mode).
- Rules tuned with real-user data.

### Phase 5: v0.3, CI and memory
- CI use: build on the existing CLI (`dart run jankproof_mcp prove`, see `packages/jankproof_mcp/README.md`) with a baseline branch, exit codes for pass/fail, and a GitHub Action.
- Heap growth per screen; "disposed but never garbage-collected" leaks.

### Phase 6: AI agents (shipped early, 2026-12-14)
- [x] MCP server `jankproof_mcp` with the tools start_app, restart_app, stop_app, connect, status, record_start, record_stop, slow_frames and prove; `prove` returns a per-screen verdict with numbers. Also runs as a CLI (`dart run jankproof_mcp <command>`).
- [x] Instructions for assistants: the server's built-in workflow, a Claude Code skill and a paste-in instructions snippet (`ai/`).

### Phase 7: Upstream to official Flutter DevTools
- With real usage evidence, open an issue on `flutter/devtools` proposing before/after comparison and the layer test for the Performance page. A bonus, not something the plan depends on.

### Later ideas (not committed)
- Import Sentry slow-screen data as scenarios.
- Sharing scenarios across devices and screen sizes.
- Text input and system-dialog replay.

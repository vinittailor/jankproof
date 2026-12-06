# Decision log

Append only. Newest at the bottom. Each entry: date, decision, why.

## 2026-12-05: Drop the "plain-English jank explainer" as the core
**Decision:** Don't build a product whose main value is explaining jank in plain English.
**Why:** DevTools already shows per-frame hints, and at least five pub.dev packages (sleuth, dev_tools_light, frame_insights, jank_scout, frameguard) shipped similar features in the last 1–6 months. It would get lost.

## 2026-12-05: Core idea is Record → Fix → Prove, inside DevTools
**Decision:** Build around recording an interaction, replaying it exactly, and giving a statistical before/after verdict with the cause explained, delivered as a DevTools extension with zero-config mode.
**Why:** No tool found combines replay, comparison and explanation. DevTools placement avoids the measurement distortion of in-app overlays. It also fits the owner's "safer AI-assisted coding" positioning (agents can prove their changes).

## 2026-12-05: Validate with a 2-day throwaway spike first
**Decision:** Prove that replays give consistent numbers before building the product.
**Why:** The whole product depends on it. Kill criterion: identical replays varying more than about 5–10% with no fix.
**Result so far (day 1, Windows):** passed. See `SPIKE_RESULTS.md`.

## 2026-12-05: Compare percentiles, not janky-frame counts
**Decision:** Verdicts are based on p50/p90 build and raster times; janky-frame count is shown but never the sole basis.
**Why:** In the spike, a real 9.4% improvement left the janky-frame count unchanged at 55, because frames were still just over budget.

## 2026-12-05: Choose the name before creating the real repo
**Decision:** Keep the working name "PerfLens" for the spike only. Pick and check the final name before creating the product repo.
**Why:** pub.dev names are permanent (packages can't be renamed or deleted), and the name spreads into imports, the DevTools config, the repo and marketing.

## 2026-12-05: CPU attribution moves to v0.2; layer test moves into v0.1
**Decision:** Per-frame CPU-sample attribution is deferred; the layer A/B test ships in v0.1.
**Why:** Competitors already offer CPU attribution. The layer test is unique and turns guesses into evidence.

## 2026-12-05: AI tooling
**Decision:** Use the official Dart and Flutter agent tooling: the `dart-flutter` Claude plugin from `flutter/agent-plugins` (Flutter skills plus Dart MCP server), the Dart skills from `dart-lang/skills`, and the `debugging-devtools-extensions` skill from `flutter/devtools/.agents`. Don't use Flutter's old `docs/rules` files.
**Why:** These are maintained by the Flutter and Dart teams. Flutter removed the rules files in favour of skills. All files were reviewed on 2026-12-05 (no scripts or risky content in the skills we use). The agent's auto mode blocks it from installing plugins or skills into its own config, so the user runs the install.
**Install (user runs):**
```
claude plugin marketplace add flutter/agent-plugins
claude plugin install dart-flutter@dart-flutter
```
The plugin already bundles copies of the Dart skills, so `dart-lang/skills` is not installed separately (it would duplicate them). Only the DevTools skill is copied by hand into the workspace `C:\Vicky\Projects\.claude\skills\debugging-devtools-extensions\`, from `github.com/flutter/devtools` (`.agents/skills/debugging-devtools-extensions`).

## 2026-12-05: Before/after runs are interleaved, and the environment is measured every run
**Decision:** The Prove view alternates "before" and "after" replays (A B A B ...) instead of running all of one then all of the other. Every run records the real display rate (median gap between frames) and later CPU signals; a comparison is flagged or refused if they changed.
**Why:** In the spike the laptop's state drifted mid-batch (frame count 480 → 265 → 490 for identical code; p90 +32% within one wheel batch). Run-to-run replay was exact, so the noise came from the machine, not the replay. Interleaving makes drift affect both sides equally.

## 2026-12-05: Recorder captures all scroll input types
**Decision:** Record and replay click-and-drag/touch, trackpad pan-zoom, and mouse-wheel scroll events.
**Why:** The owner's first recording was empty because they scrolled with a mouse wheel. Real users scroll every way.

## 2026-12-05: Verdicts use paired differences, not group averages
**Decision:** The Prove verdict is computed from pairs (each "after" run against the "before" run right next to it): the median paired change, how many pairs agree, and a flag on pairs where the environment changed between the two runs.
**Why:** In the A/B spike under simulated load, pairs found the true 10% fix in 10/10 cases (median −9.6%), while comparing the two groups' ranges was ambiguous (they overlapped).

## 2026-12-06: Name and real-phone test come last
**Decision:** Build the product under the working name; choose the final name and test on a real Android phone just before the first publish.
**Why:** The owner's choice: neither blocks building. This replaces the 2026-12-05 plan to choose the name before creating the repo. Renaming is cheap until the first publish, because pub.dev names only become permanent once published.

## 2026-12-06: Detect emulators and warn
**Decision:** When the connected device is an emulator or simulator, the tab shows a warning that timings don't reflect real phones, and the Findings view doesn't present GPU verdicts as the app's fault.
**Why:** On the Android emulator even the light demo list was GPU-bound (p90 28 ms vs a 16.7 ms budget) because of software graphics. Replay and comparison still work there, so before/after checks stay useful.

## 2026-12-06: Replay waits until the app is ready before each gesture
**Decision:** Replays are timing-based within a gesture, but before each gesture starts the replayer waits until the app is "ready" and shifts the rest of the recording later. The replay check reports touches that landed while data was loading and refuses a verdict when the runs differ.
**Why:** With random loading times (300–1600 ms, like a network), 3 of 10 pure-timing replays scrolled a loading spinner instead of the list. Waiting until ready brought this to 0/10.
**"Ready" signal (to design in Phase 2):** a general signal is needed. Candidates: count in-flight HTTP requests through `HttpOverrides` (covers `http`, `dio` and anything built on `dart:io`), plus an optional manual hook for other async work (for example `PerfLens.track(future)`). Spinner animations mean "no frames scheduled" can't be the signal.

## 2026-12-06: Phase 0 closed; warm-up and outlier logic built in the engine
**Decision:** Phase 0 is complete. Automatic warm-up and outlier flagging are built properly in the Phase 2 engine instead of the throwaway spike.
**Why:** Every feasibility question is answered (see `SPIKE_RESULTS.md`, "Phase 0 conclusion"). Warm-up and outlier rules are engine logic that needs unit tests, not more spike code.

## 2026-12-06: Detect "app not visible / no frames"
**Decision:** The tab reports a clear error when the connected app draws no frames or has a 0x0 window, instead of showing empty or zero numbers.
**Why:** On the emulator, two test runs produced only zeros because the emulator screen was asleep or hidden.

## 2026-12-06: Product name is JankProof (`jankproof`)
**Decision:** The product is **JankProof**. The same string `jankproof` is used for the pub.dev package, the GitHub repo (`github.com/vinittailor/jankproof`), and the domain (`jankproof.dev`). This replaces the earlier plan to choose the name last; the real-phone test still happens just before publishing.
**Why:** The owner chose it from the checked candidates. "Jank" is the exact term Flutter docs and developers search for (SEO), and "Proof" names the unique feature (proving a fix worked). On 2026-12-06 it was free on pub.dev, as a GitHub user/org name, and as `.com`, `.dev` and `.app` domains, and a web search found no product with the name. Free is not reserved: the package is claimed only by publishing and the domain only by buying it. Trademark registries were not checked.
**Runners-up (all free on 2026-12-06):** JankReplay (`jank_replay`), JankDoctor (`jank_doctor`), JankCheck, SmoothCheck, PerfReplay. Rejected: PerfLens (`.com`/`.app` taken), PerfProof and StutterLab (`.com` taken), FrameProof, Jankless, JankLab, Framewise (GitHub name taken), FrameDoctor (`.dev` taken).

## 2026-12-06: Engine is its own pure-Dart package, with these thresholds

- **Where:** `packages/jankproof_engine`, no Flutter imports, `publish_to: none` for now. Why: the DevTools tab, the later CLI and the MCP tool all need the same maths and wording, and pure Dart tests run fast with `dart test`. Whether to publish it is decided before the CLI ships.
- **Verdict test:** paired changes (each after run against the before run just before it), median paired change, and a two-sided sign test. A change counts when p < 0.05 **and** the median change is at least 3%. Why: the sign test needs no assumption about how frame times are distributed; 3% is below what the spike could clearly detect (10%) but above build-to-build noise.
- **At least 6 pairs:** a sign test can't reach p < 0.05 with 5 pairs even if all agree (p = 0.0625). The tab will ask for 10.
- **Headline metric:** p90 of whichever thread (UI or raster) was slower before the change. p50 and the other thread are still compared and shown.
- **Replay check, two kinds of problem.** Blocking (different screens opened, a gesture landed while loading, Back didn't close a page): the scenario isn't repeatable, so no verdict at all. Dropping (no frames, duration more than 5% off with waits excluded, display rate more than 10% off the typical run): only that pair is left out, and the user is told.
- **Outlier pairs** (more than 3 robust standard deviations, at least 3 points, from the median change) are reported, not removed; the median already resists them. Frame count is only a note (it varies with loading time, per the spike).
- **Warm-up:** at least 2 runs, stop when the last two agree within 3%, give up after 6 and say the machine is unsteady.
- **Rules:** a screen needs at least 3 janky frames and 5% janky to get a card; 10% is a warning and 25% critical. R1/R2 when 70% of janky frames are over budget on one thread only, otherwise R3. R4 at 10 janky frames in a row. R5 at 3 janky frames within 500 ms of a screen opening. E1 no frames, E2 emulator, E3 measured refresh rate more than 15% off the reported one.

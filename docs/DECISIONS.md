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
The plugin already bundles copies of the Dart skills, so `dart-lang/skills` is not installed separately (it would duplicate them). Only the DevTools skill is copied by hand into the maintainer's local workspace skills folder, from `github.com/flutter/devtools` (`.agents/skills/debugging-devtools-extensions`).

## 2026-12-05: Before/after runs are interleaved, and the environment is measured every run
**Decision:** The Prove view alternates "before" and "after" replays (A B A B ...) instead of running all of one then all of the other. Every run records the real display rate (median gap between frames) and later CPU signals; a comparison is flagged or refused if they changed.
**Why:** In the spike the laptop's state drifted mid-batch (frame count 480 → 265 → 490 for identical code; p90 +32% within one wheel batch). Run-to-run replay was exact, so the noise came from the machine, not the replay. Interleaving makes drift affect both sides equally.

## 2026-12-05: Recorder captures all scroll input types
**Decision:** Record and replay click-and-drag/touch, trackpad pan-zoom, and mouse-wheel scroll events.
**Why:** The first human test recording was empty because it was made with a mouse wheel. Real users scroll every way.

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

## 2026-12-06: App side: how the in-app part works

- **Clean restart before every recording and replay:** `JankProof.wrap(app)` rebuilds the whole app subtree (fresh state, first screen, scroll at top) in the same isolate, so DevTools stays connected. It shows an empty frame first; otherwise widgets with a GlobalKey (for example a `navigatorKey`) would carry their old state over. Globals and caches are not reset.
- **One clock:** screen changes are stamped with `SchedulerBinding.currentSystemFrameTimeStamp`, the timestamp the engine gives each frame, which matches `FrameTiming` vsync start. Verified on Windows (frames split cleanly between screens in every run). Not yet checked on Android.
- **No dependencies:** the published package depends only on Flutter and posts plain JSON in the engine's format. The engine stays unpublished for now.
- **Leave out frames drawn while loading:** found on the example: random loading times (0.3 to 1.6 s) changed how many spinner frames each run had, which made an unchanged screen look 25% slower in 6 of 6 pairs once. With these frames left out, frame counts per run went from 307 to 447 down to 270 to 274, and the unchanged screen came out "no clear change" in every later batch.
- **Judge both threads:** the verdict uses whichever thread's p90 clearly changed, not the thread that was slower before. Found on the example: a UI-thread fix was missed because the raster p90 was the bigger number.
- **Compare per screen:** `proveEachScreen` gives a verdict for the whole scenario and for each screen with at least 30 frames per run. Found on the example: the changed home screen was "no clear change" overall but 6 of 6 pairs faster on its own.
- **Small changes on fast frames can be missed, and that's accepted:** a 0.5 ms change on 1 ms frames was found in 3 of 4 batches; the miss said "no clear change", never a wrong direction. Real jank (frames near or over budget) is steadier relative to its size (spike: under 1% spread at 9 ms).
- **HTTP loading detection** wraps `dart:io` `HttpClient` (covers `package:http` and `dio` on mobile and desktop) from request open until the body is read, cancelled or fails, with a 60 s cap per request. Web is out of scope (stub).
- **Leak tracking is Debug only:** Flutter reports object creation and disposal only in Debug builds. Objects created while a screen is on top and not disposed 2 s after it closes are reported per screen.
- **Release builds verified clean:** the release build of the example contains none of JankProof's strings; the profile build does.
- **Open: switching between "before" and "after" code.** Profile builds can't hot reload, so true A B A B alternation needs both versions in one build. Built: `JankProof.isAfter` (the app reads it; Prove sets it before each replay). The alternative is two separate sessions (all "before" runs, rebuild, all "after" runs), which is simpler for users but loses pairing (the spike showed group comparisons are unclear when the machine drifts). Owner to decide which the Prove view leads with.

## 2026-12-06: Prove uses one build with JankProof.isAfter (option A)

**Decision (owner):** the Prove view leads with option A: both versions in one profile build behind `JankProof.isAfter`, replayed alternately A B A B. A two-session "quick check" (option B) may come later, clearly marked as less certain.
**Why:** pairing is what made verdicts trustworthy on a drifting machine (spike) and on the example app (6 of 6 pairs).

## 2026-12-06: DevTools tab behaviour

- **Replacement pairs:** when the replay check throws pairs out (non-blocking problems such as the screen dropping to 60 Hz), Prove runs replacement pairs, up to 50% more than asked, before giving up. Found in the first end-to-end run: three runs at 60 Hz left 4 of 6 pairs and the verdict was refused. Blocking problems (the replay did something different) still stop at once.
- **isAfter check:** the app counts reads of `JankProof.isAfter` per replay; if the "after" replays never read it, Prove warns that both sides ran the same code.
- **Live leaves out unnamed frames** when screens are named: they are the blank frames drawn while JankProof restarts the app. In zero-config mode all frames go in one "All frames" row.
- **"No frames" (E1) is not shown in Live:** an idle Flutter app draws nothing, so it's normal there. Replays check it themselves.
- **Zero-config mode** uses Flutter's own `Flutter.Frame` events (no screen names, no Prove); the tab says what to add for more.
- **Example demo change is 2 ms per row:** at 0.5 ms the change on ~1 ms frames was found in only some batches (power limit, see "App side"); 2 ms is found in 6 of 6 pairs every time, which is what an end-to-end test needs.

## 2026-12-14: Real phone test

- **Headline thread = the one that moved the most milliseconds**, not percent. On the phone, removing a blur cut raster time by about 9.5 ms while the UI thread grew about 4 ms (the CPU clocks down when the GPU has less to do); percent picked the UI thread and called a fix "slower". The other thread's change still appears as a note.
- **"Not sure yet" verdict wording** when the change is at least the minimum effect and at least 3 of 4 pairs agree but the sign test isn't met: tells the user to run more pairs instead of calling it noise.
- **Default stays 10 pairs**, so one odd pair (common on phones) still allows a clear verdict (9 of 10 gives p = 0.021). The end-to-end test now uses the default.
- **Example home demo is 8 ms per row** (was 2 ms): 2 ms was below a phone's run-to-run swing. `/detail` has a blur in "before" as the raster demo.

## 2026-12-14: Live chart

- **Owner feedback:** couldn't scroll the chart, couldn't select a frame, no axis numbers. The chart is now a stateful widget that follows live until the user moves back; its position is kept by frame start time, so new frames streaming in don't shift what the user is looking at.
- **Mouse wheel moves through time over the chart** (Ctrl + wheel zooms). The page doesn't scroll while the pointer is on the chart, the usual behaviour for timelines.
- **The frame panel says what each thread usually means and points to the CPU Profiler** for "which function". JankProof doesn't attribute CPU time to code yet, and the panel doesn't pretend it does (principle 1).

## 2026-12-14: Where in your code, and Copy for AI

- **CPU attribution is in v0.1 (was v0.2).** Verified on a real phone in profile mode: `getCpuSamples(isolate, vsyncStart, uiTime + 1.5 ms)` returns about one sample per ms for that frame, with function names, `file:///` paths and line numbers. FrameTiming's vsync time and the VM profiler use the same clock. The app's code is the root library's package (`package:<name>/`); functions count inclusively (a function counts when it or what it called was running), ties go to the one nearer the top of the stack.
- **Only UI-thread time can be attributed.** Raster time is the engine drawing layers; the panel says so instead of showing unrelated Dart code.
- **Samples are lost for old frames** (the VM keeps a ring buffer); the panel says to pick a newer frame.
- **Copy for AI**, not an AI integration: the tab builds a plain prompt (numbers, code locations, how to put the fix behind `JankProof.isAfter`). Works with any assistant, sends nothing anywhere. Copying goes through DevTools (`CopyToClipboardExtensionEvent`): an extension's iframe may not reach the clipboard itself.
- **Budget chip is clickable.** Default is the app's reported rate (on the test phone the panel can do 90 Hz but Android runs the app at 60: SurfaceFlinger `cur:60`). The pick also words Prove's verdicts; Prove's comparison itself doesn't depend on it.
- **The slider was replaced with a scrollbar** (owner: "why a slider?"): a thumb the size of the visible part, the usual control for moving through a long timeline.
- **Chart axis scales to the slowest frame on screen** (rounded up to a grid line). The old cap at 4x the budget cut a 72.9 ms frame off at 66 ms.
- **Tab icon fixed:** `0xe9e4` is `grid_on_sharp` (hence the grid); now `0xf07ce`, `Icons.troubleshoot` (owner tried `Icons.verified` 0xe699 first) (the speed icon looked like the CPU Profiler's gauge and drew smaller).
- **Supported refresh rates aren't shown:** Flutter gives an app only its current rate (`Display.refreshRate`). Listing every mode needs Android code (`Display.getSupportedModes`), which would make `jankproof` a plugin with native code in release builds. The budget menu explains this and gives the adb command instead.

## 2026-12-14: AI assistant tool (MCP)

- **An MCP server, `jankproof_mcp`,** so an assistant can record, find slow code and run Prove itself. MCP works with Claude Code, Cursor, VS Code Copilot and others without per-tool integrations. The same tools run as a CLI for assistants without MCP.
- **Hand-written stdio JSON-RPC** (initialize, ping, tools/list, tools/call, progress, cancel) instead of an MCP SDK: about 200 lines, no extra dependency to keep up to date.
- **The VM link and Prove loop moved into the engine** (`package:jankproof_engine/vm.dart`, `ProveSession`), so the DevTools tab and the MCP server give the same verdict from the same code. The engine now depends on `vm_service` (pure Dart). The main `jankproof_engine.dart` library still has no dependencies.
- **Separate package, not part of `jankproof`:** apps add it as a dev dependency only when they use an assistant, so `jankproof` keeps depending only on Flutter. Publishing then means three packages (`jankproof`, `jankproof_engine`, `jankproof_mcp`); owner to confirm before release.
- **The recording is a file in the app folder** (`.jankproof/recording.json`): an assistant can reuse it across restarts and sessions; the user records once.
- **The assistant is told to keep the old code behind `JankProof.isAfter` and to report only what Prove measured** (server instructions and tool texts), so it can't claim a speed-up the numbers don't show.

## 2026-12-14: Two published packages, open source, professional repo

- **Owner chose: two packages on pub.dev, open source (MIT).** `jankproof` (app side and the compiled tab; depends only on Flutter) and `jankproof_mcp` (engine, VM link, MCP server and CLI; pure Dart). The engine moved into `jankproof_mcp` instead of being a third package: nobody needs it on its own, and pub.dev requires a published package's dependencies to be published too. The tab keeps one source of truth by compiling `package:jankproof_mcp/engine.dart` and `vm.dart` in.
- **Pub.dev only takes source**, so the packages are readable; the GitHub repo's visibility is a separate choice. Considered and rejected: a closed, compiled MCP binary (three platform builds per release, and developers trust readable code more in a tool that connects to their app).
- **Version 0.1.0** for the first release of both.
- **Repo run like Flutter's:** CI on every push and pull request (format, analyze with fatal infos, tests on three OSes, extension validation and rebuild, publish dry run), Flutter pinned to 3.41.1 in CI, code owners plus branch rules, publishing only from tags through GitHub's OIDC token with an approval step (no pub.dev password in CI), Dependabot, templates, a security policy with private reporting.
- **`.pubignore` in `packages/jankproof`** drops the tab's debug symbols and source maps (never loaded) and repeats that folder's `.gitignore` rules, because pub reads only one of the two.
- **Code of conduct contact:** the maintainer's GitHub profile, not an email; add an email later if the owner wants one.

## 2026-12-15: Dependabot skips SDK-pinned test packages

- **Dependabot ignores `test`, `test_api`, `test_core` and `matcher` for pub.** `flutter_test` pins `test_api` to the SDK's version (0.7.9 on Flutter 3.41.1), so Dependabot's `test` 1.32.0 bump (PR #2) could not resolve. Checked locally: `flutter pub get` fails. These move by hand together with `FLUTTER_VERSION` in CI.

## 2026-12-15: Repository hardening and AI-readiness

- **Third-party actions pinned by full commit SHA** (version in a comment), in both workflows. Dependabot updates SHA pins like tags. A moved tag can't change what the publish job runs.
- **CI fails when the committed tab is stale:** after rebuilding the tab, CI compares `main.dart.js` with the committed one. `flutter_bootstrap.js` and `.last_build_id` change on every build, so they are not compared.
- **Publish job checks more before publishing:** the tagged commit must be on `main`, then `flutter analyze --fatal-infos` and the package's tests run. Flutter version shared through `FLUTTER_VERSION` in both workflows. Concurrency group per tag, never cancelled.
- **`AGENTS.md` is a public guide** for any contributor's AI assistant. The maintainer's own session rules and machine details moved to `CLAUDE.local.md` (git-ignored; Claude Code loads it automatically). Personal machine details were removed from `docs/`.
- **`ai/` folder and `llms.txt`** so developers can point their own assistant at JankProof: a Claude Code skill, a tool-agnostic instructions snippet, and a link index in the llmstxt.org format. The MCP README documents only client config formats that were checked.
- Older entries that mention `packages/jankproof_engine` describe the state at the time; the engine now lives in `packages/jankproof_mcp` (see 2026-12-14).

## 2026-12-16: Logo in the tab, the READMEs and on the web page

- **The tab's header shows the JankProof logo** in place of the plain text name, with one version for light themes and one for dark. It is a PNG asset, so the tab needs no SVG package. Screen readers still read "JankProof".
- **DevTools' own tab bar keeps the Material icon** (`Icons.troubleshoot`). An extension can only give `materialIconCodePoint` there, so the JankProof J can't be used.
- **Package READMEs use a banner with its own dark background**, because one transparent logo can't be readable on both light and dark pages. The repository README switches between two logo files by theme.
- **The extension's `config.yaml` version follows the package** (0.1.0, was 0.0.1).

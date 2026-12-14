# Session handoff

*Last updated: 2026-12-06. The short "where we stopped" note. Update it at the end of any session that changes what's pending.*

## 1. Status

- **Phase 2 in progress** (`docs/ROADMAP.md`). Phase 1 (real repo) done 2026-12-06. Phase 2 items 1 (engine) and 2 (app-side package) done, item 3 (DevTools tab) mostly done (layer test left), all 2026-12-06. Phase 0 (feasibility spike) is done; results in `docs/SPIKE_RESULTS.md`, prototype code in `C:\Vicky\Projects\perf_replay_spike\` (reference only).
- Name: **JankProof** (`jankproof`), chosen 2026-12-06 (see DECISIONS). The real-phone test still happens just before publishing.
- Repo `C:\Vicky\Projects\JankProof\` created 2026-12-06: pub workspace with `packages/jankproof` (published package, placeholder API), `packages/jankproof_devtools` (placeholder DevTools tab that shows the connection state), `example/` (plain list app). `flutter pub get` and analysis are clean; the tab builds, is copied into the package, and `devtools_extensions validate` passes.
- **Git:** pushed to `github.com/vinittailor/jankproof` (Phase 1 `a05e70e`, engine `d56efc5`). The app-side package and the tab are not committed yet (the owner's commit after the app-side step did not land).

## 2. Next tasks, in order

1. ~~Phase 1 exit test~~ **Passed 2026-12-06:** the jankproof tab appears in DevTools for `example/` and says "Connected". Tab icon fixed 2026-12-14 (`0xe9e4` was `grid_on_sharp`; now `0xf07ce`, `Icons.troubleshoot` (owner tried `Icons.verified` 0xe699 first)).
2. ~~Create the GitHub repo and push~~ Done 2026-12-06.
3. ~~Engine~~ **Done 2026-12-06:** `packages/jankproof_engine` (pure Dart, no Flutter): statistics, paired comparison with a sign test, warm-up, outlier pairs, replay check, rules R1 to R6 plus environment checks E1 to E3, verdict wording. 56 unit tests pass (`dart test` in that folder). `dart run tool/sample_verdicts.dart` prints sample wording for review. Thresholds and why: DECISIONS 2026-12-06 "Engine".
4. ~~App-side package~~ **Done 2026-12-06** (`packages/jankproof/lib/`, 28 tests): `JankProof.wrap` (clean app restart before each record/replay), `JankProof.observer()` (screen names), frame feed labelled by screen, recorder and replayer with wait-until-ready, automatic HTTP loading detection plus `JankProof.track`, the `JankProof.isAfter` A/B switch, leak tracking (Debug only), emulator detection, service extensions and events (`lib/src/protocol.dart`). Verified on the Windows example in profile mode with `packages/jankproof_devtools/tool/drive_replay.dart` (drives replays over the VM service and runs the engine): replay check passed in every run, the deliberate home-screen change was found per screen (6 of 6 pairs) while the unchanged `/detail` screen gave "no clear change". Release build checked: no JankProof code inside. Details: DECISIONS 2026-12-06 "App side".
5. ~~Before/after switching~~ **Owner chose option A (2026-12-06):** one profile build with `JankProof.isAfter`, alternating A B A B.
6. ~~DevTools tab~~ **Mostly done 2026-12-06** (`packages/jankproof_devtools/lib/src/`): `link.dart` (VM service connection, zero-config fallback via `Flutter.Frame`), `live_controller.dart`, `prove_controller.dart` (record, automatic warm-up, alternating pairs, replacement pairs when the replay check throws some out, isAfter-never-read warning), `ui/` (status chips, Live chart and per-screen table, Findings cards incl. leak cards, Prove steps and per-screen verdict cards). 14 tests (fakes) plus `test/live_app_test.dart`, an end-to-end Prove against the running example (set `JANKPROOF_VM_URI`): home screen 64% faster in 6 of 6 pairs, `/detail` no clear change, twice in a row. Built into the package and validated. **Not yet seen by a human in DevTools:** owner to open the tab and check the look and the Record/Prove flow by hand.
7. ~~Live chart usability~~ **Done 2026-12-14** (`ui/frame_chart.dart`, 6 tests in `test/frame_chart_test.dart`): ms axis and time axis, drag / mouse wheel / arrows / slider to move back in time ("Follow live" returns), zoom (buttons or Ctrl + wheel), click a bar for that frame's numbers (UI, raster, budget, over by how much, which thread, frames-in-a-row, what that thread usually means), previous/next over-budget frame. Second round the same day, after the owner's review: the slider became a real scrollbar (drag the thumb, click the track); pinch / Ctrl + wheel zoom; **"Where in your code"**: clicking a frame reads the VM's CPU samples for that frame's UI time and lists the app's own functions with file:line and share of samples (`attributeCpu` in the engine, `VmAppLink.frameCode`); verified on the phone (`_slowLabel lib/main.dart:50` for the slowest home frame, `test/live_app_test.dart` second test); **Copy for AI** (`framePrompt`: numbers, code locations, and how to wrap the fix in `JankProof.isAfter` so Prove can check it); clickable budget chip (60/90/120/144 Hz or the app's rate, also used for Prove's wording). Still open: merge duplicate R5 cards.
7c. ~~Two packages, open source, professional repo~~ **Done 2026-12-14:** the engine moved into `packages/jankproof_mcp` (`lib/engine.dart`, `lib/vm.dart`); `packages/jankproof_engine` is gone. Published packages: `jankproof` 0.1.0 and `jankproof_mcp` 0.1.0 (`publish_to: none` removed; both names were free on pub.dev on 2026-12-14). Added: CI (`.github/workflows/ci.yaml`), tag-based publishing to pub.dev (`publish.yaml`), Dependabot, CODEOWNERS, issue and PR templates, CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, `docs/RELEASING.md`, `.pubignore` (drops debug symbols from the 12 MB tab), `.gitattributes`, changelogs, package examples, pub.dev READMEs. Publish dry runs pass except for the uncommitted-changes warning. **Owner:** GitHub settings and the first manual publish, see `docs/RELEASING.md` "One-time setup".
7b. ~~AI assistant tool~~ **Done 2026-12-14:** `packages/jankproof_mcp`, an MCP server (stdio JSON-RPC, no SDK dependency) plus a CLI. Tools: start_app, restart_app, stop_app, connect, status, record_start/stop (saved in `<app>/.jankproof/recording.json`), slow_frames (slowest frames with the app's functions and file:line), prove. The VM link and the Prove loop moved into the engine (`package:jankproof_engine/vm.dart`, `ProveSession`) so the tab and the MCP server share them. Verified on the phone through the CLI and over stdio: record, slow_frames named `_slowLabel main.dart:50`, prove said 46% faster in 10 of 10 pairs, start_app built and connected in 43 s. 15 tests. **Owner to decide before release:** publish `jankproof_engine` and `jankproof_mcp` as separate packages (current setup), or fold them into `jankproof`.
8. **Next:** the layer test (Findings): switch opacity/clip/physical-shape layers off for a few seconds and measure the raster change. 
9. Example app with deliberately janky screens (it already uses the deep-mode API and has an `isAfter` demo on the home list); README; pub.dev checks.
10. ~~Real Android phone test~~ **Passed 2026-12-14** on a vivo V2135 (Android 13): home 50% faster on UI time and `/detail` 67% faster on raster time, both 10 of 10 pairs; Back and loading waits replayed. It found two engine fixes (headline by milliseconds; "Not sure yet" wording) and the example's home demo is now 8 ms per row. Details: SPIKE_RESULTS 2026-12-14.
11. **Last, just before publishing:** re-check `jankproof` is still free on pub.dev. Optional: buy `jankproof.dev`.

Spike scripts for re-measuring (run inside `C:\Vicky\Projects\perf_replay_spike\`): `run_variant.ps1`, `run_ab.ps1` + `ab_analyze.py`, `run_nav.ps1` + `nav_analyze.py`, `emu_analyze.py`. Saved human wheel recording: `perf_replay_spike/results/wheel_recording.json`.

## 3. Environment facts (verified 2026-12-05)

- Flutter 3.41.1 stable, Dart 3.11.0, DevTools 2.54.1 (a newer Flutter exists; not upgraded).
- No physical phone available. `adb` is not on PATH. Android SDK at `C:\Users\vinit\AppData\Local\Android\sdk`.
- Emulators: `Pixel_10a`, `Pixel_Fold` (`flutter emulators --launch Pixel_10a`). The user runs the emulator inside Android Studio; it shows up as `emulator-5554`. If its screen sleeps, the app gets a 0x0 window: wake it with `adb -s emulator-5554 shell input keyevent KEYCODE_WAKEUP` (adb: `C:\Users\vinit\AppData\Local\Android\sdk\platform-tools\adb.exe`).
- Android licenses: on 2026-12-05 the user agreed to accept them (`flutter doctor --android-licenses`). Not yet verified; check `flutter doctor` before the emulator test.
- Laptop: Intel i5-10200H, Balanced power plan, ~40% background CPU load while VS Code and Claude run. Display 120 Hz (budget 8.33 ms), but the real rate can drop mid-test. `flutter build windows --profile` works.
- The user scrolls with a mouse wheel.

## 4. AI tooling (installed 2026-12-05)

- Official plugin `dart-flutter@dart-flutter` 1.0.7, user scope: Flutter and Dart skills plus the Dart MCP server (`dart mcp-server`). Installed with the Claude Code CLI at `C:\Users\vinit\.local\bin\claude.exe`.
- `C:\Users\vinit\.local\bin` is **not on PATH** yet. Call the CLI by full path, or the user adds the folder to their user PATH.
- The `/plugin` slash command is not available in the VS Code extension; manage plugins with the CLI.
- DevTools skill copied to `C:\Vicky\Projects\.claude\skills\debugging-devtools-extensions\`.
- Confirmed working 2026-12-05 after a VS Code reload: Dart MCP server connected (`list_devices`, `analyze_files` OK), `dart-flutter:*` skills and `debugging-devtools-extensions` loaded. Plugin MCP servers need no separate approval prompt.

## 5. Open questions

- CPU-sample attribution ("which function"): v0.2 (current plan) or v0.1.
- Cause of the occasional outlier run right after warm-up, and of the mid-batch drift (likely display rate and CPU state).
- Why the record-mode app once hung after recording (could not reproduce from file).

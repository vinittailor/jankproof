# Instructions for AI agents: JankProof

Standing rules for every AI session on this repo. JankProof is a Flutter DevTools extension that finds jank, explains it in plain English, and proves a fix worked by replaying a recorded interaction before and after.

## 1. Start of every session

1. Read `docs/HANDOFF.md`: where we stopped, the next task, environment facts.
2. `docs/ROADMAP.md` is the plan to the finished product (phases with exit tests). Know which phase we're in.
3. Open `docs/CONTEXT.md` (product vision, architecture, scope, competitors) and `docs/DECISIONS.md` (decision log) only for the detail the task needs.
4. `docs/SPIKE_RESULTS.md` has the measured numbers from the Phase 0 prototype. The prototype code is in `C:\Vicky\Projects\perf_replay_spike\` (reference only; don't extend it).
5. Don't state versions, numbers, package facts or competitor details from memory. Check these files or the live source, and say so when something isn't written down.

## 2. Repo layout

| Path | What it is |
| :--- | :--- |
| `pubspec.yaml` | Pub workspace root. Run `flutter pub get` here only. |
| `packages/jankproof/` | Published package. App-side code in `lib/`. The compiled DevTools tab lives in `extension/devtools/build/` and **must** be committed and published. |
| `packages/jankproof_devtools/` | Source of the DevTools tab (Flutter web, `devtools_extensions`). Never published on its own. `lib/src/link.dart` talks to the app; controllers hold the logic; `ui/`. Only `ui/session.dart` may import `devtools_extensions` (it needs a browser; everything else is tested on the VM with `test/fake_link.dart`). |
| `packages/jankproof_mcp/` | **Published.** Pure Dart. The engine (`lib/engine.dart`, sources in `lib/src/engine/`: statistics, paired comparison, warm-up, replay check, rules, CPU attribution, verdict wording; all maths and wording live here, never in the UI), the link to a running app (`lib/vm.dart`: `VmAppLink`, `ProveSession`), and the MCP server and CLI for AI assistants (`bin/jankproof_mcp.dart`, `lib/src/tools.dart`). The tab compiles `engine.dart` and `vm.dart` in. Test with `dart test`. |
| `example/` | Demo app; uses the deep-mode API (`JankProof.wrap`, `observer`, `track`, `isAfter`). Deliberately janky screens come later in Phase 2. |
| `docs/` | HANDOFF, ROADMAP, CONTEXT, DECISIONS, SPIKE_RESULTS. |

## 3. Product principles (never break these)

1. **Evidence over guesses.** Every verdict comes from measured numbers. When the cause is uncertain, say so and offer a test (for example the layer A/B test), never a confident guess.
2. **Profile mode is the truth.** Timing verdicts are disabled in Debug mode, with a message telling the user to run `--profile`. Leak and rebuild checks may run in Debug.
3. **Zero release overhead.** App-side code is gated with `kReleaseMode` so it's stripped from release builds. Nothing from the extension ships in the app.
4. **Refuse to compare when replays don't match.** The replay check (same screens, no touches before ready, steady display rate, duration) must pass before a before/after verdict is shown.
5. **Plain English.** Every finding answers What, Where, Why, and what to try next.

## 4. Technical facts already verified (don't re-research)

- Frame data: `SchedulerBinding.addTimingsCallback` (app side) and the `Flutter.Frame` VM service event (zero-config side). `FramePhase` lives in `dart:ui`.
- Replay sends synthetic `PointerEvent`s through `GestureBinding.instance.handlePointerEvent`, keeping recorded timestamps so fling velocity is identical. Record touch/drag, trackpad pan-zoom and mouse-wheel scroll events.
- Verdicts use **paired** before/after runs (A B A B ...), the median paired change and pair agreement. Compare p50/p90, not janky-frame counts. p99 and worst frame are noisy.
- Measure the real display rate per run (median gap between frames); Windows can drop to ~60 Hz while Flutter reports 120 Hz.
- Before each replayed gesture, **wait until the app is ready** (no loads pending): in-flight HTTP via `HttpOverrides` plus `JankProof.track`. Frames drawn while loading are left out of the numbers.
- `JankProof.wrap` is called before `runApp`, so `init` must call `WidgetsFlutterBinding.ensureInitialized()` (a crash found on the real app; unit tests can't see it, `test/startup_test.dart` guards it).
- Compare **per screen** (`proveEachScreen`): unchanged screens dilute a fix when the whole scenario is compared.
- CPU attribution: `VmService.getCpuSamples(isolateId, vsyncStartMicros, uiMicros + 1500)` gives that frame's samples (same clock as `FrameTiming`), with `file:///` paths and lines in profile mode. Verified on a real phone 2026-12-14.
- Detect emulators (warn; timings not phone-like) and "app not visible / no frames" (0x0 window).
- DevTools extension: `devtools_extensions` 0.5.1 and `devtools_app_shared` 0.5.1 work with Flutter 3.41.1. `config.yaml` is in `packages/jankproof/extension/devtools/`.

## 5. Commands

```
flutter pub get                                   # repo root
cd packages/jankproof_mcp; dart test              # engine + MCP server tests
dart run tool/sample_verdicts.dart                # (in packages/jankproof_mcp) print sample verdict wording
cd packages/jankproof_devtools
dart run devtools_extensions build_and_copy --source=. --dest=../jankproof/extension/devtools
dart run devtools_extensions validate --package=../jankproof
dart run tool/drive_replay.dart <ws-uri> [pairs]   # drive replays on a running profile app and print verdicts
flutter test                                      # tab tests (fakes)
cd example; dart run jankproof_mcp help           # MCP server / CLI usage (no args = MCP server on stdio)
$env:JANKPROOF_VM_URI='<ws-uri>'; flutter test test/live_app_test.dart   # end-to-end Prove against the running example
```
Get `<ws-uri>` from `flutter run --profile` output ("Dart VM Service ... available at http://127.0.0.1:PORT/TOKEN=/" becomes `ws://127.0.0.1:PORT/TOKEN=/ws`). Profile builds can't hot reload: restart the app after app-side changes.
Rebuild and copy the tab after every change in `packages/jankproof_devtools/`, then commit the updated `extension/devtools/build/`.

## 6. Tools and skills

- Official Dart and Flutter skills (plugin `dart-flutter`): `dart-flutter:dart-run-static-analysis` before finishing any Dart change, `dart-flutter:dart-add-unit-test` for the engine, `dart-flutter:flutter-add-integration-test` for replay scenarios, `debugging-devtools-extensions` for the DevTools tab.
- Dart MCP server tools (`analyze_files`, `run_tests`, `launch_app`, `hot_reload`, `get_runtime_errors`): prefer them over shell commands.
- Run analysis before saying Dart work is done.

## 7. Git and GitHub

- Repo standards (2026-12-14): CI in `.github/workflows/ci.yaml` (format, `flutter analyze --fatal-infos`, tests on Linux/Windows/macOS, tab validation, publish dry run) must stay green; releases go out by tag through `.github/workflows/publish.yaml` (see `docs/RELEASING.md`). Keep `CHANGELOG.md` of each published package current. Contributor rules: `CONTRIBUTING.md`.

- The user commits and pushes. Make the changes, then give the exact `git add` / `git commit` / `git push` commands. Never `--no-verify`. Never add a `Co-Authored-By: Claude ...` line or any AI attribution to commits, PRs or files (owner's strict rule).
- Repo: `github.com/vinittailor/jankproof`. Ask before anything outward-facing (pushing, publishing).

## 8. After meaningful work

- Update `docs/HANDOFF.md` (what's done, what's next).
- Add an entry to `docs/DECISIONS.md` for any non-trivial choice (date, decision, why). Append only.
- Update `docs/CONTEXT.md` if scope, architecture or research changed; `docs/ROADMAP.md` checkboxes when a phase item is done.
- Explain each step in plain terms; the user is learning publishing and performance tooling along the way.

## 9. Windows notes

- PowerShell 5.1 (no `&&`). Git Bash is also available.
- `flutter build windows --profile` works (Visual Studio Build Tools are installed).
- Android emulator runs inside Android Studio as `emulator-5554`; wake a sleeping screen with `adb -s emulator-5554 shell input keyevent KEYCODE_WAKEUP`.

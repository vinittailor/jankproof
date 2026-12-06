# Session handoff

*Last updated: 2026-12-06. The short "where we stopped" note. Update it at the end of any session that changes what's pending.*

## 1. Status

- **Phase 1 (real repo) DONE 2026-12-06; next is Phase 2** (`docs/ROADMAP.md`). Phase 0 (feasibility spike) is done; results in `docs/SPIKE_RESULTS.md`, prototype code in `C:\Vicky\Projects\perf_replay_spike\` (reference only).
- Name: **JankProof** (`jankproof`), chosen 2026-12-06 (see DECISIONS). The real-phone test still happens just before publishing.
- Repo `C:\Vicky\Projects\JankProof\` created 2026-12-06: pub workspace with `packages/jankproof` (published package, placeholder API), `packages/jankproof_devtools` (placeholder DevTools tab that shows the connection state), `example/` (plain list app). `flutter pub get` and analysis are clean; the tab builds, is copied into the package, and `devtools_extensions validate` passes.
- **Git:** local repo initialised, nothing committed. The user creates `github.com/vinittailor/jankproof`, then commits and pushes (commands in the session that created the repo; see also AGENTS.md section 7).

## 2. Next tasks, in order

1. ~~Phase 1 exit test~~ **Passed 2026-12-06:** the jankproof tab appears in DevTools for `example/` and says "Connected". Cosmetic: the tab shows a grid icon, not the intended "speed" icon; `materialIconCodePoint` `0xe9e4` needs a code point DevTools knows (fix in Phase 2).
2. User: create the GitHub repo and push the first commit.
3. **Phase 2 starts:** the plain-Dart engine (`packages/jankproof_devtools/lib/src/engine/` or a separate pure-Dart package) with unit tests: statistics, paired comparison, automatic warm-up, outlier flags, replay check, rules R1–R6, verdict wording.
4. App-side package (`packages/jankproof/lib/`): frame timings, NavigatorObserver, record/replay with wait-until-ready, leak tracking, stripped from release builds.
5. DevTools tab: Live, Findings (layer test), Prove.
6. Example app with deliberately janky screens; README; pub.dev checks.
7. **Last, just before publishing (owner's decision 2026-12-06):** test on a real Android phone (raster/GPU jank). Re-check `jankproof` is still free on pub.dev. Optional: buy `jankproof.dev`.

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

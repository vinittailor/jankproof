# Guide for AI coding assistants: JankProof

This file is for any AI coding assistant (Claude Code, Copilot, Cursor, Codex, Gemini and others) helping a contributor work on this repository. Humans can read it too; the full contributor guide is [CONTRIBUTING.md](CONTRIBUTING.md).

If you want an assistant to *use* JankProof in your own Flutter app (not work on JankProof itself), see [ai/README.md](ai/README.md) instead.

## 1. What the project is

JankProof finds jank in a Flutter app, shows which of the app's functions ran during slow frames, and proves a fix worked by replaying one recorded interaction with the old and the new code, alternating in pairs, and comparing per screen. It ships as two pub.dev packages:

- `jankproof`: goes into the user's app and adds a tab to Flutter DevTools.
- `jankproof_mcp`: the measuring engine plus an MCP server and command line, so AI assistants can run the same steps.

## 2. Repository layout

| Path | What it is |
| :--- | :--- |
| `pubspec.yaml` | Pub workspace root. Run `flutter pub get` here only. |
| `packages/jankproof/` | **Published.** App-side code in `lib/` (frame timings, screen names, record and replay, `JankProof.isAfter`; depends only on Flutter). The compiled DevTools tab lives in `extension/devtools/build/` and **must** be committed and published. `extension/devtools/config.yaml` describes the tab. |
| `packages/jankproof_devtools/` | Source of the DevTools tab (Flutter web, `devtools_extensions`). Never published on its own. `lib/src/link.dart` talks to the app; controllers hold the logic; views are in `lib/src/ui/`. Only `lib/main.dart` and `lib/src/ui/session.dart` import `devtools_extensions` (it needs a browser); everything else is tested on the VM with `test/fake_link.dart`. |
| `packages/jankproof_mcp/` | **Published.** Pure Dart. The engine (`lib/engine.dart`, sources in `lib/src/engine/`: statistics, paired comparison, warm-up, replay check, rules, CPU attribution, verdict wording; all maths and wording live here, never in the UI), the link to a running app (`lib/vm.dart`: `VmAppLink`, `ProveSession`), and the MCP server and CLI (`bin/jankproof_mcp.dart`, `lib/src/tools.dart`). The tab compiles `engine.dart` and `vm.dart` in. |
| `example/` | Demo app using the full API (`JankProof.wrap`, `observer`, `track`, `isAfter`), with a deliberately slow list (UI thread) and a slow detail screen (raster thread). |
| `ai/` | Material for people who use JankProof with an AI assistant in their own app: a Claude Code skill and an instructions snippet. |
| `docs/` | Roadmap, context, decision log, spike results, release steps. `docs/images/` has the logo and the banner the package READMEs load from `main`, so don't rename those files. |

## 3. Product principles (never break these)

1. **Evidence over guesses.** Every verdict comes from measured numbers. When the cause is uncertain, say so and offer a test, never a confident guess.
2. **Profile mode is the truth.** Timing verdicts are disabled in debug mode, with a message telling the user to run `--profile`. Leak and rebuild checks may run in debug.
3. **Zero release overhead.** App-side code is gated with `kReleaseMode` so it is stripped from release builds. Nothing from the extension ships in the app.
4. **Refuse to compare when replays don't match.** The replay check (same screens, no touches before ready, steady display rate, duration) must pass before a before/after verdict is shown.
5. **Plain English.** Every finding answers what, where, why, and what to try next.

## 4. Technical facts already verified (don't re-research)

- Frame data: `SchedulerBinding.addTimingsCallback` (app side) and the `Flutter.Frame` VM service event (zero-config side). `FramePhase` lives in `dart:ui`.
- Replay sends synthetic `PointerEvent`s through `GestureBinding.instance.handlePointerEvent`, keeping recorded timestamps so fling velocity is identical. Record touch/drag, trackpad pan-zoom and mouse-wheel scroll events.
- Verdicts use **paired** before/after runs (A B A B ...), the median paired change and pair agreement. Compare p50/p90, not janky-frame counts. p99 and worst frame are noisy.
- Measure the real display rate per run (median gap between frames); Windows can drop to about 60 Hz while Flutter reports 120 Hz.
- Before each replayed gesture, **wait until the app is ready** (no loads pending): in-flight HTTP via `HttpOverrides` plus `JankProof.track`. Frames drawn while loading are left out of the numbers.
- `JankProof.wrap` is called before `runApp`, so `init` must call `WidgetsFlutterBinding.ensureInitialized()` (unit tests can't see this crash; `packages/jankproof/test/startup_test.dart` guards it).
- Compare **per screen** (`proveEachScreen`): unchanged screens dilute a fix when the whole scenario is compared.
- CPU attribution: `VmService.getCpuSamples(isolateId, vsyncStartMicros, uiMicros + 1500)` gives that frame's samples (same clock as `FrameTiming`), with `file:///` paths and lines in profile mode. Verified on a real Android phone on 2026-12-14.
- Detect emulators (warn: timings are not phone-like) and "app not visible / no frames" (0x0 window).
- The icon in DevTools' own tab bar can only be a Material icon (`materialIconCodePoint` in `extension/devtools/config.yaml`). The logo is shown in the tab's header instead.
- DevTools extension: `devtools_extensions` 0.5.1 and `devtools_app_shared` 0.5.1 work with Flutter 3.41.1.

## 5. Commands

Run from the repository root. Bash shown; in PowerShell use `Push-Location <dir>; ...; Pop-Location` instead of `(cd <dir> && ...)`.

```bash
flutter pub get
dart format --output=none --set-exit-if-changed packages/jankproof/lib packages/jankproof/test packages/jankproof_devtools/lib packages/jankproof_devtools/test packages/jankproof_devtools/tool packages/jankproof_mcp example/lib
flutter analyze --fatal-infos
(cd packages/jankproof_mcp && dart test)            # engine and MCP server
(cd packages/jankproof && flutter test)             # app side
(cd packages/jankproof_devtools && flutter test)    # tab, with fakes
(cd packages/jankproof_mcp && dart run tool/sample_verdicts.dart)   # print sample verdict wording

# Rebuild the DevTools tab into the published package (after any change in packages/jankproof_devtools/)
# If git status then shows build/ assets as deleted, delete packages/jankproof_devtools/build and rebuild.
(cd packages/jankproof_devtools && dart run devtools_extensions build_and_copy --source=. --dest=../jankproof/extension/devtools && dart run devtools_extensions validate --package=../jankproof)

# Against a running profile app (example/ started with flutter run --profile)
(cd packages/jankproof_devtools && dart run tool/drive_replay.dart <ws-uri> 10)
(cd packages/jankproof_devtools && JANKPROOF_VM_URI='<ws-uri>' flutter test test/live_app_test.dart)
(cd example && dart run jankproof_mcp help)          # MCP server / CLI usage (no arguments = MCP server on stdio)
```

Get `<ws-uri>` from the `flutter run --profile` output: "A Dart VM Service ... is available at `http://127.0.0.1:PORT/TOKEN=/`" becomes `ws://127.0.0.1:PORT/TOKEN=/ws`. Profile builds can't hot reload: restart the app after app-side changes.

## 6. Rules

- **Rebuild and commit the tab.** After any change in `packages/jankproof_devtools/`, run the rebuild command above and commit `packages/jankproof/extension/devtools/build/`. CI fails if the committed `main.dart.js` differs from a fresh build with the CI Flutter version (`FLUTTER_VERSION` in `.github/workflows/ci.yaml`).
- **Run the checks** in section 5 (format, analyze with `--fatal-infos`, the tests of every package you touched) before saying work is done. CI runs them on Linux, Windows and macOS.
- **Changelog.** Add a line to the package's `CHANGELOG.md` for anything a user would notice.
- **Tests with fixed numbers.** Timing logic is tested with fixed inputs, not real timers.
- **Public API** needs doc comments.
- **No secrets, no personal paths.** Never commit tokens, keys, `.env` files or machine-specific paths (user folders, local SDK paths).
- **No AI attribution.** Never add `Co-Authored-By:` lines for an AI assistant, "Generated with" footers or any other AI attribution to commits, pull requests or files. This is a strict rule of the maintainer.
- Keep the maths and wording in `packages/jankproof_mcp/lib/src/engine/` so the tab and the MCP server always agree.
- Don't state versions, numbers or competitor facts from memory; check the docs or the source.

## 7. Where the docs are

| File | What's in it |
| :--- | :--- |
| [README.md](README.md) | What JankProof is, quick start. |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Setup, the checks CI runs, pull request rules. |
| [docs/RELEASING.md](docs/RELEASING.md) | How releases are tagged and published. |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Phases and what's next. |
| [docs/CONTEXT.md](docs/CONTEXT.md) | Product scope, architecture, competitor research. |
| [docs/DECISIONS.md](docs/DECISIONS.md) | Decision log (append only: add new entries at the end, don't rewrite old ones). |
| [docs/SPIKE_RESULTS.md](docs/SPIKE_RESULTS.md) | Measured numbers from the feasibility prototype and the real-phone test. |
| [docs/HANDOFF.md](docs/HANDOFF.md) | Current status and next tasks. |
| [packages/jankproof_mcp/README.md](packages/jankproof_mcp/README.md) | MCP server setup and tools. |

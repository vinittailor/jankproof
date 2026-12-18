# Contributing to JankProof

Thanks for helping. This page covers how the repository is laid out, how to run the checks CI runs, and what a pull request needs.

## Repository layout

| Path | Published | What it is |
| :--- | :--- | :--- |
| `packages/jankproof/` | pub.dev | Goes into the user's app: frame timings, screen names, recording and replay, `JankProof.isAfter`. Also ships the compiled DevTools tab in `extension/devtools/build/`. Depends only on Flutter. |
| `packages/jankproof_mcp/` | pub.dev | The engine (`lib/engine.dart`: statistics, verdicts, findings, CPU attribution), the link to a running app (`lib/vm.dart`), and the MCP server and command line for AI assistants. Pure Dart. |
| `packages/jankproof_devtools/` | no | Source of the DevTools tab (Flutter web). Compiled into `packages/jankproof`. |
| `example/` | no | Demo app with a deliberately slow list (UI thread) and a slow detail screen (raster thread). |
| `docs/` | no | Roadmap, decisions, release steps, logo images. |

## Set up

Install Flutter 3.41 or newer (CI uses the version in `FLUTTER_VERSION` in `.github/workflows/ci.yaml`), then at the repository root (a pub workspace):

```
flutter pub get
```

## Checks (the same as CI)

Run these from the repository root. Each block starts and ends there, so you can paste them one after another.

Bash (Linux, macOS, Git Bash on Windows):

```bash
dart format --output=none --set-exit-if-changed packages/jankproof/lib packages/jankproof/test packages/jankproof_devtools/lib packages/jankproof_devtools/test packages/jankproof_devtools/tool packages/jankproof_mcp example/lib
flutter analyze --fatal-infos
(cd packages/jankproof_mcp && dart test)
(cd packages/jankproof && flutter test)
(cd packages/jankproof_devtools && flutter test)
```

PowerShell:

```powershell
dart format --output=none --set-exit-if-changed packages/jankproof/lib packages/jankproof/test packages/jankproof_devtools/lib packages/jankproof_devtools/test packages/jankproof_devtools/tool packages/jankproof_mcp example/lib
flutter analyze --fatal-infos
Push-Location packages/jankproof_mcp; dart test; Pop-Location
Push-Location packages/jankproof; flutter test; Pop-Location
Push-Location packages/jankproof_devtools; flutter test; Pop-Location
```

To fix formatting instead of only checking it, run the same `dart format` command without `--output=none --set-exit-if-changed`.

End-to-end checks against a real app (not run in CI): start `example/` with `flutter run --profile`, turn the address it prints (`http://127.0.0.1:PORT/TOKEN=/`) into `ws://127.0.0.1:PORT/TOKEN=/ws`, then from the repository root:

```bash
(cd packages/jankproof_devtools && JANKPROOF_VM_URI='ws://127.0.0.1:PORT/TOKEN=/ws' flutter test test/live_app_test.dart)
```

```powershell
Push-Location packages/jankproof_devtools; $env:JANKPROOF_VM_URI='ws://127.0.0.1:PORT/TOKEN=/ws'; flutter test test/live_app_test.dart; Pop-Location
```

## Changing the DevTools tab

After any change in `packages/jankproof_devtools/`, rebuild the tab into the published package and commit the result (including `packages/jankproof/extension/devtools/build/`). CI rebuilds the tab and fails if the committed `main.dart.js` differs from the rebuilt one. From the repository root:

```bash
(cd packages/jankproof_devtools && dart run devtools_extensions build_and_copy --source=. --dest=../jankproof/extension/devtools && dart run devtools_extensions validate --package=../jankproof)
```

```powershell
Push-Location packages/jankproof_devtools; dart run devtools_extensions build_and_copy --source=. --dest=../jankproof/extension/devtools; dart run devtools_extensions validate --package=../jankproof; Pop-Location
```

Build with the same Flutter version CI uses (`FLUTTER_VERSION` in `.github/workflows/ci.yaml`), or the compiled output may differ.

If `git status` then shows files under `packages/jankproof/extension/devtools/build/` as deleted (fonts, logos, `manifest.json`), the web build was stale and skipped its assets. Delete `packages/jankproof_devtools/build/` and run the rebuild again.

To try it in DevTools: run `example/` in profile mode and open the DevTools link it prints.

## Principles

Changes are judged against these:

1. **Evidence over guesses.** Every verdict comes from measured numbers. If a cause is uncertain, say so.
2. **Profile mode is the truth.** No timing verdicts in debug mode.
3. **Nothing in release builds.** App-side code is guarded by `kReleaseMode`.
4. **Refuse to compare runs that don't match.** The replay check must pass before a before/after verdict.
5. **Plain English.** Every finding says what, where, why, and what to try.

All maths and wording live in `packages/jankproof_mcp/lib/src/engine/`, never in the UI, so the tab and the MCP server always agree.

## Pull requests

- One topic per pull request. For larger changes, open an issue first to agree on the approach.
- Add or update tests. Timing logic needs tests with fixed numbers, not real timers.
- Add a line to the package's `CHANGELOG.md` for anything a user would notice.
- Public API needs doc comments.
- CI must pass, and a code owner reviews every pull request before it merges.
- No AI attribution lines (such as `Co-Authored-By:` an AI assistant) in commits, pull requests or files. You are the author of what you submit.
- Never commit secrets, tokens or personal machine paths.

If you use an AI coding assistant on this repository, it reads [AGENTS.md](AGENTS.md).

## Releases

Maintainers release by pushing a tag; see [docs/RELEASING.md](docs/RELEASING.md).

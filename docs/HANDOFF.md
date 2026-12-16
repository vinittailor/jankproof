# Session handoff

*Last updated: 2026-12-16. The short "where we stopped" note. Update it at the end of any session that changes what's pending.*

## 1. Status

- **Phase 2 in progress** (`docs/ROADMAP.md`): getting v0.1 of both packages ready for pub.dev. Phase 0 (feasibility spike, results in `docs/SPIKE_RESULTS.md`) and Phase 1 (real repo) are done.
- Two packages, both version 0.1.0, not published yet: `jankproof` (app side plus the compiled DevTools tab) and `jankproof_mcp` (engine, VM link, MCP server and CLI). The engine lives in `packages/jankproof_mcp/lib/engine.dart` (sources in `lib/src/engine/`); there is no separate engine package.
- **Git:** repository hardening and AI-assistant support were pushed on 2026-12-16 (`de3d9b2`). The logo and documentation changes made later that day still need to be committed.
- **Release check (2026-12-16):** format, analyze, all tests, extension validation and both publish dry runs pass locally. Both names were still free on pub.dev. On `de3d9b2` every CI job passed except `Test (macos-latest)`, which was cancelled without running (it isn't a required check).
- **Logo (2026-12-16):** in the tab's header (light and dark), the page icon and the READMEs. DevTools' own tab bar only accepts Material icons, so it keeps `Icons.troubleshoot`.
- Repository hardening (2026-12-15): actions pinned by commit SHA, CI check that the committed tab matches its source, publish workflow checks the tag is on `main` and runs analyze and tests before publishing, release-note categories, public `AGENTS.md` for contributors' assistants, `ai/` folder and `llms.txt` for people using JankProof with an AI assistant.

## 2. Next tasks, in order

1. **Maintainer: one-time GitHub and pub.dev setup** in `docs/RELEASING.md` "One-time setup" (private vulnerability reporting, `pub.dev` environment with reviewer and tag limits, rulesets, repo description and topics). Must happen before the first release tag. Checked 2026-12-16: private reporting is off, there are no rulesets, and the description and topics are empty.
2. **Maintainer decides: does 0.1.0 wait for the layer test and item 3, or do they go into the next version?** The READMEs don't promise either.
   **The layer test** (Findings): switch opacity, clip and physical-shape layers off for a few seconds and measure the raster change.
3. Merge duplicate R5 cards in Findings.
4. Try the new tab header once in real DevTools. Check the pub.dev score after publishing: `pana` crashes on Windows, so it wasn't run. A screenshot of the tab would help the README.
5. **Last, just before publishing:** re-check that `jankproof` and `jankproof_mcp` are still free on pub.dev, then the first manual publish (`docs/RELEASING.md`).

## 3. Done so far

- **Phase 1 (2026-12-06):** pub workspace, placeholder tab validated, example app. Exit test passed: the jankproof tab appears in DevTools and says "Connected".
- **Engine (2026-12-06):** statistics, paired comparison with a sign test, warm-up, outlier pairs, replay check, rules R1 to R6 plus environment checks E1 to E3, verdict wording. Now in `packages/jankproof_mcp/lib/src/engine/`. `dart run tool/sample_verdicts.dart` (in `packages/jankproof_mcp`) prints sample wording. Thresholds and reasons: DECISIONS 2026-12-06 "Engine".
- **App-side package (2026-12-06):** `JankProof.wrap` (clean app restart before each record/replay), `JankProof.observer()` (screen names), frame feed labelled by screen, recorder and replayer with wait-until-ready, automatic HTTP loading detection plus `JankProof.track`, the `JankProof.isAfter` switch, leak tracking (debug only), emulator detection, service extensions and events (`lib/src/protocol.dart`). Release build checked: no JankProof code inside. Details: DECISIONS 2026-12-06 "App side".
- **Before/after switching:** one profile build with `JankProof.isAfter`, alternating A B A B (chosen 2026-12-06).
- **DevTools tab (2026-12-06, 2026-12-14):** Live chart with ms and time axes, scrolling, zoom and per-frame details; "Where in your code" (CPU samples for the selected frame, as `file:line`); Copy for AI; clickable budget chip; Findings cards; Prove with per-screen verdict cards. End-to-end Prove test: `packages/jankproof_devtools/test/live_app_test.dart`.
- **AI assistant tool (2026-12-14):** `jankproof_mcp` MCP server (stdio JSON-RPC, no SDK dependency) and CLI. Tools: start_app, restart_app, stop_app, connect, status, record_start, record_stop, slow_frames, prove. Recording saved in `<app>/.jankproof/recording.json`. Verified on a real phone through the CLI and over stdio.
- **Real Android phone test (2026-12-14):** passed; see SPIKE_RESULTS 2026-12-14.
- **Two packages, open source (2026-12-14):** CI, tag-based publishing to pub.dev, Dependabot, CODEOWNERS, issue and PR templates, CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, `docs/RELEASING.md`, `.pubignore` for the tab's debug symbols, changelogs, package examples.

## 4. Open questions

- Cause of the occasional outlier run right after warm-up, and of the mid-batch drift (likely display rate and CPU state).
- Why the spike's record-mode app once hung after recording (could not reproduce from file).

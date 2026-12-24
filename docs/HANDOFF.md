# Session handoff

*Last updated: 2026-12-24. The short "where we stopped" note. Update it at the end of any session that changes what's pending.*

## 1. Status

- **Phase 2 in progress** (`docs/ROADMAP.md`): getting v0.1 of both packages ready for pub.dev. Phase 0 (feasibility spike, results in `docs/SPIKE_RESULTS.md`) and Phase 1 (real repo) are done.
- **Published 2026-12-17:** both packages, version 0.1.0, on pub.dev (https://pub.dev/packages/jankproof, https://pub.dev/packages/jankproof_mcp), by hand from commit `4b6d9ef` (CI green on all six jobs). Uploader is unverified (no publisher yet). No release tags pushed yet: see next tasks.
- Two packages: `jankproof` (app side plus the compiled DevTools tab) and `jankproof_mcp` (engine, VM link, MCP server and CLI). The engine lives in `packages/jankproof_mcp/lib/engine.dart` (sources in `lib/src/engine/`); there is no separate engine package.
- **Git:** logo and documentation changes were pushed on 2026-12-16 (`292f117`, CI green). The stutter-length fix, the Findings card cleanup and the chart fixes made after it still need to be committed.
- **Release check (2026-12-16):** format, analyze, all tests, extension validation and both publish dry runs pass locally. Both names were still free on pub.dev. On `de3d9b2` every CI job passed except `Test (macos-latest)`, which was cancelled without running (it isn't a required check).
- **Stutter length fixed (2026-12-16):** the frame details and rule R4 multiplied the number of slow frames by the budget, so two frames of 26 and 95 ms were called "about 17 ms". They now add up what the frames took.
- **Chart fixes (2026-12-17), from the owner's DevTools screenshots:** each screen keeps one colour in the strip under the bars (colours used to be handed out again for every view, so a screen could change colour while scrolling) and a key names them; time labels get a second decimal instead of repeating ("9.6 s" twice); the budget menu text wraps cleanly; a finding names its screen only when the title doesn't.
- **Screenshots (2026-12-17):** Live and Findings from the owner's DevTools session, in `packages/jankproof/screenshots/` (pubspec `screenshots:` and the READMEs). They predate two wording fixes ("Unnamed screen" in the key, "None of the 1 CPU samples"). A Prove screenshot was added the same day.
- **Prove on Windows (2026-12-17):** the owner's first Prove from DevTools was refused: runs switched between about 60 and 120 Hz (7 pairs thrown out), most likely because the browser covered the app window. The messages now say to keep the app beside the browser, and "1 pairs" reads "1 pair". With the app beside the browser, the next Prove passed: "Fixed", p90 UI time 51.26 ms to 2.16 ms, 10 of 10 pairs (Windows, 120 Hz).
- **0.1.1 published 2026-12-19** (`jankproof` only; `jankproof_mcp` stays 0.1.0): the first release published by GitHub Actions. The owner pushed `2aae749` (CI green), created the GitHub release `jankproof-v0.1.1` on github.com, and the Publish run passed; pub.dev shows 0.1.1 at 16:12 UTC. Automatic publishing works end to end.
- **UI and raster help (2026-12-18, in 0.1.1):** an info button (`lib/src/ui/threads_help.dart`) in the chart legend and in a frame's details opens a short explanation of the UI and raster threads and of slow APIs (waiting doesn't slow frames; decoding the reply on the UI thread can). Asked for by the owner so beginners understand the terms. Goes into 0.1.1. The first rebuild after it lost the tab's assets (stale web build); a clean rebuild fixed it, and CONTRIBUTING and AGENTS now say how.
- **Launch blog live (2026-12-24):** https://dev.to/vinittailor/how-to-find-jank-in-a-flutter-app-and-prove-your-fix-worked-55g5 (cover from `marketing/projects/jankproof/launch/cover/`). Still to post, after the holidays: LinkedIn with the launch video, X, Bluesky, Reddit r/FlutterDev, then Hashnode and Medium copies pointing back to Dev.to. All texts are in `marketing/projects/jankproof/launch/` (outside the repo).
- **Logo (2026-12-16):** in the tab's header (light and dark), the page icon and the READMEs. DevTools' own tab bar only accepts Material icons, so it keeps `Icons.troubleshoot`.
- Repository hardening (2026-12-15): actions pinned by commit SHA, CI check that the committed tab matches its source, publish workflow checks the tag is on `main` and runs analyze and tests before publishing, release-note categories, public `AGENTS.md` for contributors' assistants, `ai/` folder and `llms.txt` for people using JankProof with an AI assistant.

## 2. Next tasks, in order

1. **Maintainer: one-time GitHub and pub.dev setup** in `docs/RELEASING.md` "One-time setup" (private vulnerability reporting, `pub.dev` environment with reviewer and tag limits, rulesets, repo description and topics). Must happen before the first release tag. Checked 2026-12-16: private reporting is off, there are no rulesets, and the description and topics are empty.
2. **0.1.1 (decided 2026-12-18):** the first version published by GitHub Actions instead of by hand. Contents: the UI and raster help (done), nothing else: pub.dev scored both 0.1.0 packages 160/160 on 2026-12-18. `jankproof` is bumped to 0.1.1 (pubspec, `extension/devtools/config.yaml`, CHANGELOG); `jankproof_mcp` stays 0.1.0 because it didn't change. Released by creating the GitHub release `jankproof-v0.1.1` on github.com, which pushes the tag. The `pub.dev` environment exists on GitHub (tag rule set, no required reviewer seen on 2026-12-18). Items 3 and 4 and the layer test wait for a later version.
   **The layer test** (Findings): switch opacity, clip and physical-shape layers off for a few seconds and measure the raster change.
3. Merge duplicate R5 cards in Findings.
4. The logo was checked in real DevTools on 2026-12-16 (dark theme, Windows). Check the pub.dev score after publishing: `pana` crashes on Windows, so it wasn't run. A screenshot of the tab would help the README.
5. **Before 0.1.1 is tagged:** turn on automated publishing on each package's pub.dev Admin tab and create the `pub.dev` environment on GitHub (RELEASING "One-time setup"). No tags or GitHub releases for 0.1.0: the 0.1.1 release notes cover the first release too. Release note drafts and the GitHub About text: `marketing/projects/jankproof/launch/github-listing.md` (outside the repo). The GitHub CLI login didn't work for the owner on 2026-12-18, so releases are made on github.com by hand. Optional: move both packages to a verified publisher.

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

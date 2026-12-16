# Replay spike: results

*The prototype code and scripts named below belong to a throwaway prototype kept outside this repository. They are named so the method can be followed; they are not needed to use or build JankProof.*

Throwaway prototype for the "Record → Fix → Prove" idea. Question: does replaying the same gesture give consistent frame numbers, and can it detect a small real change?

## Setup

- Windows desktop, profile build, 120 Hz display (8.33 ms budget). Flutter 3.41.1.
- Scripted gesture: 3 fast upward swipes plus 1 downward swipe (~5 s), replayed as touch events with the original timestamps.
- 2 warm-up replays, then 10 measured replays per batch. Frame timings from `SchedulerBinding.addTimingsCallback`.
- Run a variant: `.\run_variant.ps1 -Variant heavy|light|build_only|raster_only [-Name x] [-Iters n]`, then `python summarize.py <names>`.

## Results (2026-12-05)

| Batch | Janky frames per run | p90 UI thread | Spread of p90 UI |
| :--- | :--- | :--- | :--- |
| heavy | 55 in all 10 runs | 9.28 ms | 9.26–9.33 |
| heavy (repeat batch) | 55 in all 10 runs | 9.28 ms | 9.25–9.30 |
| heavy, 10% less build work | 54–55 | 8.41 ms | 8.36–8.55 |
| light | 0 | 0.42 ms | 0.39–0.52 |

## What we learned

1. **Replays are consistent.** Same code gives the same numbers run after run and batch after batch (p90 varies under 1%).
2. **A 10% fix is detectable.** p90 UI time dropped 9.4%, and the ranges don't overlap.
3. **Counting janky frames alone hides real improvements.** The 10% fix left the jank count at 55 because frames still went just over budget (8.41 > 8.33 ms). Percentile comparison caught it. The product should say: "Your change made frames 9% faster but they are still 0.1 ms over budget."
4. **Early runs can be outliers.** In 2 of 4 batches the first measured runs had fewer frames and higher tail times. Fix: keep warming up until 2 runs agree, and flag or re-run outliers using frame count as the check.
5. **Tail metrics (p99, worst frame) are noisy**; p50/p90 and frame count are the reliable signals.
6. The raster-heavy load (blur, opacity, clip) barely costs anything on this desktop GPU, so raster detection still needs testing on a phone.

## Results (2026-12-05, evening): human recording and environment drift

- **A human recording works.** A 10 s recording of mouse-wheel scrolling (188 wheel ticks). The first attempt captured nothing because the recorder only handled click-and-drag; the recorder now also handles mouse-wheel and trackpad pan events, and logs every event type it sees.
- **Replay timing is exact:** every replay of the human recording took 10.85 s (spread 0.1%).
- **But the machine changed state mid-batch.** Wheel replays split into two groups: runs 0–4 had ~282 frames and p90 UI 28 ms; runs 5–9 had ~190 frames and p90 UI 37 ms.
- **Re-running the day-1 scripted test** later gave 265 frames instead of 480 (p90 UI 9.53 vs 9.28 ms). A run after that, with a new real-display-rate metric, was back to 490 frames, a measured 120 Hz (8.33 ms between frames) in every run, and p90 UI 9.31 ms.
- Most likely cause: the real display rate dropped (around 60 Hz) while Flutter still reported 120 Hz (Windows dynamic refresh rate, or window focus), plus CPU load from other apps and heat. Likely, not proven: the display-rate metric was added after those runs.
- The record-mode app once hung after recording (no result after 7 minutes). Replaying the same saved recording from file worked fine. Cause unknown; the run script now has a 6-minute timeout and the app writes progress and errors to its results file.

### What this means for the product
1. **Measure the environment in every run**: the real display rate (median gap between frames), and later CPU load and heat. Show it, and refuse or flag a comparison when it changed between runs.
2. **Interleave before/after runs (A B A B ...)** instead of all "before" then all "after", so drift hits both sides equally. Standard benchmarking practice; next thing to test.
3. **Frame count is not a pure replay-consistency check.** A slower machine or display draws fewer frames for the same replay. Use replay duration and scroll positions reached for the replay check, and frame count as an environment signal.
4. Janky-frame count and p90 stayed stable through the display-rate drop in the scripted test; the much heavier wheel test was hit harder (p90 +32%).

## Results (2026-12-05, night): alternating A/B under simulated drift

Setup: one build, runs alternate A (5.0 M build iterations per item) and B (4.5 M, i.e. a true 10% fix), 2 warm-ups + 20 runs, scripted gesture. From 70 s to 140 s a background job burned CPU on 6 processes to simulate the machine getting busy (`run_ab.ps1`, `stress.py`, analysis `ab_analyze.py`).

| | Before load | During load (runs 8–16) | After load |
| :--- | :--- | :--- | :--- |
| A p90 UI | ~13.3 ms | ~14.9 ms | 13.2 ms |
| B p90 UI | ~12.0 ms | ~13.4 ms | 12.0 ms |

- **Paired comparison (each B against the A just before it): 10/10 pairs faster, median −9.6%** (true change −10%), despite the load.
- **Unpaired comparison was ambiguous:** A range 13.24–14.93 overlaps B range 11.95–13.48; median change −7.9%.
- One pair straddled the load starting (−1.3%); pair-level outlier flagging is needed.
- The display stayed at a real 120 Hz in every run; frame count dropped a little under load (446–466 vs ~485 for A).
- Absolute p90 here (13.3 ms) is higher than earlier tests (9.3 ms) because build cost became a runtime variable instead of a compile-time constant, so the compiler optimises the loop less. Comparisons only hold within one build.

**Conclusion:** alternating paired runs make "Prove" trustworthy on a machine whose speed drifts. This is the method the product will use.

## Results (2026-12-06): Android emulator

Emulator `sdk gphone16k x86 64`, Android 17 (API 37), profile mode, scripted 4 swipes replayed as touch, 2 warm-ups + 10 runs. Results print to the console (`PERFRUN` lines) because the app can't write to a Windows path; analyse with `python emu_analyze.py results/emu_light.log`.

- **Profile mode works on the emulator**, and the touch replay scrolls the list through Android's input handling.
- **Light list:** replay duration 4.33 s (spread 0.4%); measured display rate 60 Hz in every run; frame count spread 4.7%; p90 GPU 28 ms (spread 6%); p90 UI ~3 ms (spread 15%, small absolute values).
- **Heavy list:** every frame janky (UI ~75 ms, GPU ~115 ms); spreads 8–21%. The emulator is overloaded.
- Even the light list is GPU-bound on the emulator (p90 GPU 28 ms vs a 16.7 ms budget): the emulator's software graphics, not the app. **The product must detect emulators and warn that their timings don't reflect real phones.**
- First run crashed while writing the report: a metric was NaN (a percentile of an empty list). Metrics now turn NaN into -1.

## Results (2026-12-06): navigation and async loading (Windows)

Scenario (`lib/nav_scenario.dart`): fling the home list, tap the item in the middle, wait while the detail page "loads data", scroll the detail page, tap the AppBar back button, scroll home. Light list, 2 warm-ups + 10 runs per version. Run with `run_nav.ps1`, analyse with `python nav_analyze.py nav_fixed nav_jitter nav_jitter_sync`.

| Version | Same item opened every run | Runs where a touch landed before data was ready | p90 UI spread | Replay duration |
| :--- | :--- | :--- | :--- | :--- |
| Fixed 500 ms load, pure timing | yes (item 11, 10/10) | 0/10 | 20% (small values, ~0.6 ms) | 6.76 s (0.1%) |
| Random 300–1600 ms load, pure timing | yes (10/10) | **3/10** (the detail swipe hit the loading spinner) | 6% | 6.75 s (0.0%) |
| Random load + wait until ready | yes (10/10) | **0/10** | 6% | 6.75–7.45 s (waited up to 0.7 s) |

- **Navigation replays correctly:** the same item opened in all 30 runs.
- **Pure timing breaks with real-world loading times:** 3 of 10 replays did something different (scrolled a spinner instead of the list). The replay check (touches before ready) caught every one.
- **"Wait until ready" fixes it:** before each gesture the replayer waits until no load is pending, then shifts the rest of the recording later. 0/10 bad runs.
- Frame count still varies with loading time (the spinner animates longer), so frame count is not a replay-consistency check (confirms the earlier finding).
- Unexplained: in the fixed version, runs 6–9 drew ~315 frames instead of ~447, with the display at a steady 120 Hz and the same replay duration. The frame-count signal would flag these runs.
- In the spike, "ready" is an app-specific counter of pending loads. The product needs a general signal (see DECISIONS 2026-12-06).

## Results (2026-12-06): navigation on the Android emulator

Same navigation scenario on the emulator (Android 17), light list, the Back tap shifted below the status bar, and a new check that Back actually closed the page. Logs in `results/emu_nav_*.log`; analyse with `python nav_analyze.py results/emu_nav_fixed.log results/emu_nav_jitter.log results/emu_nav_jitter_sync.log`.

| Version | Same item opened | Back worked | Touches before data was ready | Replay duration spread | p90 GPU spread |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Fixed 500 ms load | 10/10 (item 16) | 10/10 | 0/10 | 0.1% | 6.0% |
| Random load, pure timing | 10/10 | 10/10 | **3/10** | 0.2% | 5.3% |
| Random load + wait until ready | 10/10 | 10/10 | **0/10** | 3.8% (waits) | 8.2% |

- **Android behaves exactly like Windows:** navigation and Back replay correctly; pure timing fails 3/10 with random loading; wait-until-ready fixes it.
- **First attempt recorded nothing for two versions:** the app saw a 0x0 window and drew no frames, most likely because the emulator screen was asleep or hidden. The app now waits up to 60 s for a visible window, then fails with a clear error. **The product must detect "app not visible / no frames" and say so** instead of showing empty numbers.

## Phase 0 conclusion (2026-12-06)

The idea is feasible. Replay is exact; a 10% change is detected; alternating pairs survive machine drift; human recordings (wheel) replay; navigation and Back replay on Windows and Android; "wait until ready" handles variable loading. Automatic warm-up and outlier flagging move into the Phase 2 engine. Design changes found: see `docs/DECISIONS.md` entries from 2026-12-05 and 2026-12-06.

## Results (2026-12-14): real Android phone

Device: a mid-range Android phone, Android 13 (API 33), profile build, the app runs at 60 Hz (the panel can do 90). `isEmulator` false. End-to-end Prove from `packages/jankproof_devtools/test/live_app_test.dart`, 10 pairs, scenario: fling the list, open a row, scroll it once loaded, tap Back (placed below the status bar with `topInset`).

- Replay, Back and wait-until-ready worked in every run; the replay check passed.
- `/` (home rows cost 8 ms each in "before"): p90 UI time 13.39 to 6.04 ms, 50% faster, 10 of 10 pairs. At 2 ms per row the phone showed no clear change: the saving was smaller than the phone's own run-to-run swing.
- `/detail` (rows blurred with `ImageFiltered` in "before"): p90 raster time 14.15 to 4.60 ms, 67% faster, 10 of 10 pairs. Raster (GPU) changes are found on a real phone.
- **Phone effect found:** in the same `/detail` runs the UI thread got slower (p90 3.26 to 7.15 ms). With less GPU work, the phone runs its CPU at a lower speed. The first headline rule (biggest percent change) reported this as "112% slower". Fixed: the headline is now the thread whose time moved the most milliseconds.
- With 6 pairs, one odd pair on the phone was enough to lose a clear verdict (sign test needs 6 of 6). The tab's default of 10 pairs tolerates one odd pair. Wording for "big change but not enough agreement" now says "Not sure yet ... run more pairs" instead of blaming noise.
- Warm-up on the phone sometimes gives up (processor speed keeps shifting); verdicts were still clear. The warning text now mentions phones.
- Phone temperature: 32.8 C before, 33.9 C after three 4-minute runs; Android thermal status 0 (no throttling) throughout.

## Not yet tested

- Wait-until-ready with real network calls (HTTP idle detection).

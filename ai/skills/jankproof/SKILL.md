---
name: jankproof
description: Find and fix jank in a Flutter app with JankProof and prove the fix with measurements. Use when the user mentions jank, stutter, dropped or slow frames, a janky scroll or slow screen in Flutter, asks which code makes frames slow, or wants to check that a performance change really made the app faster.
---

# JankProof: find slow frames, fix them, prove the fix

JankProof measures Flutter frame times in profile mode, shows which of the app's functions ran during slow frames, and proves a fix by replaying one recorded interaction alternately "before" and "after" in the same build. The `jankproof_mcp` MCP server gives you the tools below. Every claim you make about speed must come from its numbers.

## Check the setup first

1. The app's `pubspec.yaml` has `jankproof` under `dependencies` and `jankproof_mcp` under `dev_dependencies`. If not, add them and run `flutter pub get`.
2. `main()` wraps the app: `runApp(JankProof.wrap(const MyApp()));`
3. The app's `MaterialApp` (or each `Navigator`) has `navigatorObservers: [JankProof.observer()]`. Named routes give readable screen names.
4. The `jankproof` MCP server is registered (for Claude Code: `claude mcp add --transport stdio --scope project jankproof -- dart run jankproof_mcp`, run in the app folder). If the tools are missing, tell the user how to add the server instead of guessing numbers. Setup for other clients: https://pub.dev/packages/jankproof_mcp

Import for app code: `import 'package:jankproof/jankproof.dart';`

## Tools

| Tool | Use it to |
| :--- | :--- |
| `start_app` | Run `flutter run --profile` in the project and connect. Optional `device`, `project_dir`. Takes a minute or more on a phone. |
| `connect` | Connect to an app the user already started in profile mode, with the VM service address `flutter run` printed (`vm_uri`). |
| `status` | See build mode, display rate, frame budget, emulator warning, whether a recording exists, and the next step. |
| `record_start`, `record_stop` | Record the slow interaction once. The user does it on the device; it's saved in `.jankproof/recording.json` and reused. |
| `slow_frames` | Replay the recording once and list the slowest frames with the app's functions that ran (`file:line`). Optional `side` (`before`/`after`), `top`, `seconds`. |
| `prove` | Replay before/after in pairs (default 10, at least 6) and give a verdict per screen. Takes a few minutes. |
| `restart_app` | Rebuild and restart after editing code. Profile builds can't hot reload. |
| `stop_app` | Stop the app the server started. |

## Workflow

1. `start_app`, or `connect` with the address the user's `flutter run --profile` printed.
2. Call `status`. If there is no recording: call `record_start`, ask the user to do the slow interaction on the device (scroll the list, open the screen, go back), **wait for them to say they're done**, then call `record_stop`.
3. `slow_frames`: read which of the app's functions ran during the slowest frames. `file:line` is where each function starts, not the exact slow line. Raster-thread (drawing) slowness has no Dart line: look for costly layers (blur, opacity, clips, shadows, large images).
4. Make the fix **behind the switch, keeping the old code**, so both versions are in one build:

   ```dart
   if (JankProof.isAfter) {
     // new code
   } else {
     // old code
   }
   ```

   or inline: `child: JankProof.isAfter ? FastRow(index: i) : SlowRow(index: i),`

5. `restart_app`.
6. `prove`. Report the verdict to the user as measured, with its numbers (for example "46% faster, p90 UI time 11.86 ms to 6.85 ms, 10 of 10 pairs faster").
7. If the fix is proven, remove the `JankProof.isAfter` switch and keep only the new code. If not, say so and try something else or ask the user.

## Rules

- **Profile mode only.** Debug-mode timings are not real. If `status` says debug, restart with `start_app` (it uses `--profile`).
- **Never claim a speed-up without a `prove` verdict.** "Should be faster" is a guess; say it is unproven until `prove` has run.
- **Report "not sure yet" honestly.** If `prove` says the result is unclear or not sure yet, tell the user that, and offer to run more pairs. Don't round it up to a win.
- **Prefer a physical device.** If `status` reports an emulator, tell the user its timings are not like a real phone and suggest a device for the final `prove`.
- If `prove` refuses to compare because replays didn't match, report why and fix the cause (for example loading that JankProof can't see: wrap it in `JankProof.track(future)`).
- Keep the app on screen and don't ask the user to touch it while `slow_frames` or `prove` replays.
- The recording belongs to one device and screen size. Record again after switching devices.

## Without MCP

The same tools run from a terminal in the app folder: `dart run jankproof_mcp status --vm-uri <address>`, `record`, `slow-frames`, `prove --pairs 10`, `help`.

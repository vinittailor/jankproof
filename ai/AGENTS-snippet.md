# JankProof instructions for your AI assistant

Paste the block below into your own Flutter project's instructions file, whichever your assistant reads: `AGENTS.md`, `CLAUDE.md`, a file in `.cursor/rules/`, `.github/copilot-instructions.md`, or `GEMINI.md`. Change the paths if your app isn't at the project root.

It assumes the app depends on `jankproof` and `jankproof_mcp` and that the `jankproof` MCP server is registered with your assistant ([setup](https://pub.dev/packages/jankproof_mcp)).

---

```markdown
## Performance: JankProof

This app uses JankProof (packages `jankproof` and `jankproof_mcp`) to find jank and prove performance fixes. When working on slow frames, janky scrolling, stutter or any change meant to make the app faster:

- Use the `jankproof` MCP tools: start_app (or connect), status, record_start and record_stop (the user does the slow interaction on the device, then tells you they're done), slow_frames, restart_app, prove. Without MCP, run the same steps in a terminal in the app folder: `dart run jankproof_mcp help`.
- Measure in profile mode only. Debug timings are not real. Prefer a physical device; emulator timings are not like a real phone.
- Put every performance fix behind the switch and keep the old code until it is proven:
  `JankProof.isAfter ? newCode() : oldCode()` (import 'package:jankproof/jankproof.dart'). Profile builds can't hot reload: call restart_app after editing.
- Run prove and report its verdict with its numbers. Never say a change is faster without a prove verdict. If prove says "Not sure yet" or no clear change, say so.
- When prove confirms the fix, remove the JankProof.isAfter switch and keep only the new code.
- Keep `JankProof.wrap(...)` in main() and `JankProof.observer()` in navigatorObservers. They do nothing in release builds.
- The recording is in `.jankproof/recording.json`. It belongs to one device; record again on a different device.
```

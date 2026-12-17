<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/jankproof-logo-dark.svg">
    <img src="docs/images/jankproof-logo-light.svg" alt="JankProof" width="320">
  </picture>
</h1>

[![CI](https://github.com/vinittailor/jankproof/actions/workflows/ci.yaml/badge.svg)](https://github.com/vinittailor/jankproof/actions/workflows/ci.yaml)
[![jankproof on pub.dev](https://img.shields.io/pub/v/jankproof.svg?label=jankproof)](https://pub.dev/packages/jankproof)
[![jankproof_mcp on pub.dev](https://img.shields.io/pub/v/jankproof_mcp.svg?label=jankproof_mcp)](https://pub.dev/packages/jankproof_mcp)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Find jank in your Flutter app, see which code causes it, and prove your fix worked by replaying the same interaction before and after.

**Record, fix, prove.** You record an interaction once (scroll the feed, open a screen). JankProof replays it with your old code and your new code, alternating in pairs, checks that every replay did the same thing, and tells you per screen whether the change is faster:

> Frames are 46% faster (p90 UI time from 11.86 ms to 6.85 ms). Based on 10 before/after pairs: 10 faster, 0 slower.

## What it looks like

**Live:** every frame against your display's budget. Click a slow frame to see which of your functions ran during it.

![The Live view: a frame chart with slow frames in red, and the details of one slow frame](packages/jankproof/screenshots/live.png)

**Findings:** what is slow, where, why, and what to try next.

![The Findings view: cards that say what is slow, where, why and what to try](packages/jankproof/screenshots/findings.png)

**Prove:** the result of replaying the example app's list before and after its fix, 10 times each.

![A Prove result: the list's slowest frames became 96% faster, 10 of 10 pairs](packages/jankproof/screenshots/prove.png)

## Packages

| Package | For | |
| :--- | :--- | :--- |
| [`jankproof`](packages/jankproof) | Your app and Flutter DevTools: live frame chart, the code behind each slow frame, plain-English findings, and Prove. | [pub.dev](https://pub.dev/packages/jankproof) |
| [`jankproof_mcp`](packages/jankproof_mcp) | AI coding assistants (Claude Code, Cursor, VS Code Copilot, any MCP client): the same steps as tools, so an assistant can find slow code, change it and prove the result. | [pub.dev](https://pub.dev/packages/jankproof_mcp) |

## Quick start

```yaml
dependencies:
  jankproof: ^0.1.0
```

```dart
void main() => runApp(JankProof.wrap(const MyApp()));

MaterialApp(navigatorObservers: [JankProof.observer()], ...);
```

```
flutter run --profile
```

Open the DevTools link that `flutter run` prints and select the **jankproof** tab. The [package README](packages/jankproof/README.md) covers Prove and `JankProof.isAfter`.

## Use with AI assistants

`jankproof_mcp` lets Claude Code, VS Code Copilot, Cursor, Gemini CLI and any other MCP client record an interaction, find the slow code, change it behind `JankProof.isAfter` and prove the result. For Claude Code, from your app folder:

```
claude mcp add --transport stdio --scope project jankproof -- dart run jankproof_mcp
```

- [MCP server setup and tools](packages/jankproof_mcp/README.md), including other clients and monorepos.
- [Claude Code skill](ai/skills/jankproof/SKILL.md): copy it into your project as `.claude/skills/jankproof/`.
- [Instructions snippet](ai/AGENTS-snippet.md) for your project's `AGENTS.md`, `CLAUDE.md`, Cursor rules or Copilot instructions.
- [`llms.txt`](llms.txt): a link index of these docs for AI tools.

## How it measures

- Frame times come from Flutter's own `FrameTiming` in profile mode. Debug-mode timings are not used for verdicts.
- Before/after runs are **paired and alternated** (A B A B), so a phone warming up or a background task affects both sides equally. The verdict uses the median paired change and how many pairs agree, with a sign test.
- Every replay is checked against the recording: same screens opened, no touch before the screen finished loading, a steady display rate. Pairs that fail are replaced or the comparison is refused.
- "Where in your code" comes from the Dart VM's CPU samples taken during the selected frame.
- Release builds contain no JankProof code.

### Why at least 6 pairs?

Each pair comes out "faster" or "slower". If your change did nothing, each pair would still land one way or the other by chance, like a coin toss. JankProof only counts a result when that much agreement would happen by luck less than 5% of the time (a two-sided sign test, p < 0.05). Below 6 pairs, even a perfect result can't get there:

| Pairs, all agreeing | Chance of that by luck |
| :--- | :--- |
| 3 | 25% (1 in 4) |
| 4 | 12.5% (1 in 8) |
| 5 | 6.25% (1 in 16) |
| 6 | 3.1% (1 in 32) |
| 10 | 0.2% (1 in 512) |

With 6 pairs, every pair has to agree. With 10, one pair may disagree and the result still counts. A change also has to be at least 3% to count.

Prove takes longer with more pairs and with a longer recording, so record only the part you want to fix: a 5-second recording is much quicker to prove than a 15-second one.

## Repository

| Path | What it is |
| :--- | :--- |
| `packages/jankproof/` | Published. App-side code, plus the compiled DevTools tab. |
| `packages/jankproof_mcp/` | Published. Engine, VM link, MCP server and command line. |
| `packages/jankproof_devtools/` | Source of the DevTools tab, compiled into `jankproof`. |
| `example/` | Demo app with a deliberately slow list and a slow detail screen. |
| `ai/` | Claude Code skill and instructions snippet for using JankProof with an AI assistant. |
| `docs/` | Roadmap, decisions, [release process](docs/RELEASING.md) and logo images. |

## Contributing

Issues and pull requests are welcome. AI assistants working on this repository should read [AGENTS.md](AGENTS.md). See [CONTRIBUTING.md](CONTRIBUTING.md) for setup and the checks CI runs, and [SECURITY.md](SECURITY.md) for reporting security problems privately. Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md).

## License

[MIT](LICENSE)

# jankproof_mcp

![JankProof: find Flutter jank, prove your fix worked](https://raw.githubusercontent.com/vinittailor/jankproof/main/docs/images/jankproof-banner.png)

[![pub package](https://img.shields.io/pub/v/jankproof_mcp.svg)](https://pub.dev/packages/jankproof_mcp)
[![CI](https://github.com/vinittailor/jankproof/actions/workflows/ci.yaml/badge.svg)](https://github.com/vinittailor/jankproof/actions/workflows/ci.yaml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/vinittailor/jankproof/blob/main/LICENSE)

Lets an AI coding assistant find jank in your Flutter app, see which of your functions caused it, and prove its fix worked. It is an [MCP](https://modelcontextprotocol.io) server, so it works with Claude Code, Cursor, VS Code Copilot and any other MCP client. It uses [JankProof](https://github.com/vinittailor/jankproof) to measure.

The assistant doesn't guess whether a change made the app faster. It replays the same interaction with the old and the new code, in pairs, and reports what the numbers show.

## Setup

Use a physical device when you can: emulator timings are not like a real phone.

1. Your app uses `jankproof`: `JankProof.wrap(MyApp())` in `main()` and `JankProof.observer()` in `navigatorObservers`.
2. Add this package as a dev dependency of the app:

   ```yaml
   dev_dependencies:
     jankproof_mcp: ^0.1.0
   ```

3. Register the server with your assistant (below). Every client starts the same command: `dart run jankproof_mcp`, run in the Flutter app folder.

### Claude Code

From the app folder:

```
claude mcp add --transport stdio --scope project jankproof -- dart run jankproof_mcp
```

This writes `.mcp.json` in the app folder. Commit it so everyone on the team gets the server.

### `.mcp.json` (Claude Code and newer VS Code Copilot)

The file that command writes, if you prefer to create it by hand in the project root:

```json
{
  "mcpServers": {
    "jankproof": {
      "command": "dart",
      "args": ["run", "jankproof_mcp"]
    }
  }
}
```

Newer versions of GitHub Copilot in VS Code also read a workspace-root `.mcp.json` in this format.

### VS Code with Copilot (`.vscode/mcp.json`)

VS Code's own file uses `servers`, not `mcpServers`:

```json
{
  "servers": {
    "jankproof": {
      "type": "stdio",
      "command": "dart",
      "args": ["run", "jankproof_mcp"]
    }
  }
}
```

The server runs in the workspace folder, so open the Flutter app folder as the workspace (or see "Monorepos" below).

### Cursor (`.cursor/mcp.json`)

```json
{"mcpServers": {"jankproof": {"command": "dart", "args": ["run", "jankproof_mcp"]}}}
```

### Gemini CLI (`.gemini/settings.json`)

```json
{
  "mcpServers": {
    "jankproof": {
      "command": "dart",
      "args": ["run", "jankproof_mcp"],
      "cwd": "/path/to/your_app"
    }
  }
}
```

`cwd` is the Flutter app folder. Gemini CLI doesn't allow underscores in server names, so keep the name `jankproof`.

### Any other MCP client

Codex, Windsurf and other MCP clients work too. Give them a stdio server with:

- command: `dart`
- arguments: `["run", "jankproof_mcp"]`
- working directory: the Flutter app folder

### Monorepos and global configs

`dart run jankproof_mcp` only works in a folder whose `pubspec.yaml` depends on `jankproof_mcp`. If your assistant starts servers somewhere else (a monorepo root, or a config shared by every project), install the command once and tell it where the app is:

```
dart pub global activate jankproof_mcp
```

Then register the command `jankproof_mcp` with the arguments `["--project", "path/to/your_app"]`. The server picks the app folder in this order: the `--project` argument, then the `JANKPROOF_PROJECT` environment variable, then the folder it was started in. The recording is kept in `<app folder>/.jankproof/`.

### Teach your assistant the workflow

The server sends its workflow to the assistant when it connects. For assistants that also read project instructions, the repository has a [Claude Code skill](https://github.com/vinittailor/jankproof/tree/main/ai/skills/jankproof) and a [snippet for AGENTS.md, CLAUDE.md, Cursor rules or Copilot instructions](https://github.com/vinittailor/jankproof/blob/main/ai/AGENTS-snippet.md).

## What the assistant can do

| Tool | What it does |
| :--- | :--- |
| `start_app` | Runs `flutter run --profile` and connects. Timings are only real in profile mode. |
| `connect` | Connects to an app you already started (paste the address `flutter run` prints). |
| `status` | Build mode, refresh rate and frame budget, and the next step. |
| `record_start`, `record_stop` | You do the slow interaction once on the device; it is saved in `.jankproof/recording.json`. |
| `slow_frames` | Replays the recording and lists the slowest frames with the functions that ran during them, as `file:line`. |
| `prove` | Replays "before" and "after" in pairs and gives a verdict per screen, for example "46% faster, 10 of 10 pairs". |
| `restart_app`, `stop_app` | Profile builds can't hot reload, so the assistant restarts the app after editing code. |

The assistant puts its change behind a switch so both versions are in one build:

```dart
title: Text(JankProof.isAfter ? fastLabel(i) : slowLabel(i)),
```

When `prove` confirms the change is faster, the assistant removes the switch and keeps the new code.

## Without MCP

Every tool also runs from the command line:

```
dart run jankproof_mcp status --vm-uri http://127.0.0.1:PORT/TOKEN=/
dart run jankproof_mcp record --vm-uri ...        # press Enter to stop
dart run jankproof_mcp slow-frames --vm-uri ...
dart run jankproof_mcp prove --vm-uri ... --pairs 10
dart run jankproof_mcp help
```

## The engine

The measuring engine behind JankProof is in this package too, as plain Dart: `package:jankproof_mcp/engine.dart` (statistics, paired comparison, findings, CPU attribution, verdict wording) and `package:jankproof_mcp/vm.dart` (talking to a running app over the VM service). The JankProof DevTools tab is built from the same code, so the tab and the assistant always give the same verdict.

## Limits

- The file and line point to where each function starts. CPU samples say which function was running, not which line inside it.
- Raster-thread jank (drawing) has no line of Dart code; the answer lists the usual causes instead.
- `prove` takes a few minutes. Keep the app on screen while it runs.

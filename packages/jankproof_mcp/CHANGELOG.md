## 0.1.0

First release.

- MCP server for AI coding assistants (Claude Code, Cursor, VS Code Copilot, any MCP client) with the tools `start_app`, `restart_app`, `stop_app`, `connect`, `status`, `record_start`, `record_stop`, `slow_frames` and `prove`.
- The server takes `--project <folder>` (or the `JANKPROOF_PROJECT` environment variable) for the Flutter app folder; without either it uses the current folder.
- The same tools as a command line: `dart run jankproof_mcp <tool>`. Only `--seconds`, `--top` and `--pairs` are read as numbers, so all-digit device ids and folder names stay as text.
- Tools that change the session run one at a time; `status` answers at once. Device ids are checked before `flutter run` starts, and `connect` warns when the app is on another machine.
- Stopping the server (end of input, Ctrl+C, or SIGTERM outside Windows) cancels running calls and stops the app it started, including Flutter's child processes on Windows.
- JSON-RPC: malformed messages get an error instead of stopping the server; batches are answered for protocols before 2025-06-18 and refused from 2025-06-18; a request the client cancelled gets no answer.
- The JankProof engine (`package:jankproof_mcp/engine.dart`): statistics, paired before/after comparison, replay check, findings rules, CPU attribution and verdict wording. Also used by the JankProof DevTools tab.
- The link to a running app (`package:jankproof_mcp/vm.dart`): `VmAppLink` and `ProveSession`. A Prove stops with a clear message when the app draws no frames during warm-up.
- `package:jankproof_mcp/jankproof_mcp.dart` exposes the MCP server types (`McpServer`, `ToolDef`, `ToolResult`, `ToolContext`) for hosting tools of your own.

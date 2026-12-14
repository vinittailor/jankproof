## 0.1.0

First release.

- MCP server for AI coding assistants (Claude Code, Cursor, VS Code Copilot, any MCP client) with the tools `start_app`, `restart_app`, `stop_app`, `connect`, `status`, `record_start`, `record_stop`, `slow_frames` and `prove`.
- The same tools as a command line: `dart run jankproof_mcp <tool>`.
- The JankProof engine (`package:jankproof_mcp/engine.dart`): statistics, paired before/after comparison, replay check, findings rules, CPU attribution and verdict wording. Also used by the JankProof DevTools tab.

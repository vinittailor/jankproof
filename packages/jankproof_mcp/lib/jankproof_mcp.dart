/// A small Model Context Protocol server (JSON-RPC 2.0 over stdio lines).
///
/// JankProof's own tools are used through the `jankproof_mcp` executable:
/// run `dart run jankproof_mcp help`. This library exposes the server and
/// tool types so you can host MCP tools of your own: build [ToolDef]s,
/// pass them to [McpServer] and call [McpServer.serve].
///
/// The measuring engine is in `package:jankproof_mcp/engine.dart`, and the
/// link to a running app in `package:jankproof_mcp/vm.dart`.
library;

import 'src/server.dart';
import 'src/tools.dart';

export 'src/server.dart';
export 'src/tools.dart' show ToolContext, ToolDef, ToolResult;
export 'src/version.dart';

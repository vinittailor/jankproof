/// JankProof for AI coding assistants: an MCP server (and a small command
/// line) that finds slow frames, names the code that ran during them, and
/// proves a fix by replaying the same interaction before and after.
library;

export 'src/launcher.dart';
export 'src/server.dart';
export 'src/session.dart';
export 'src/tools.dart';
export 'src/version.dart';

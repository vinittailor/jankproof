/// Talking to a running app that uses package:jankproof, over the Dart VM
/// service: [VmAppLink] (frames, record, replay, CPU samples) and
/// [ProveSession] (warm-up, alternating pairs, verdicts). Pure Dart, shared
/// by the DevTools tab and the MCP server.
library;

export 'engine.dart';
export 'src/vm/link.dart';
export 'src/vm/prove_session.dart';

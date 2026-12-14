/// The JankProof measuring engine, in plain Dart with no Flutter imports.
///
/// - [RunMetrics]: numbers for one run of frames.
/// - [WarmupPolicy]: when warm-up replays can stop.
/// - [checkReplays]: did every replay do the same thing?
/// - [prove]: paired before/after comparison and a plain-English verdict.
/// - [attributeCpu]: which of your functions ran during a frame;
///   [framePrompt]: the same as a request for an AI assistant.
/// - [analyzeFrames] and [checkEnvironment]: finding cards (rules R1 to R6,
///   E1 to E3).
library;

export 'src/engine/code.dart';
export 'src/engine/frames.dart';
export 'src/engine/prove.dart';
export 'src/engine/replay_check.dart';
export 'src/engine/rules.dart';
export 'src/engine/stats.dart';
export 'src/engine/warmup.dart';

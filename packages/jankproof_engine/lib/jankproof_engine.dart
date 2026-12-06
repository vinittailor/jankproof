/// The JankProof measuring engine, in plain Dart with no Flutter imports.
///
/// - [RunMetrics]: numbers for one run of frames.
/// - [WarmupPolicy]: when warm-up replays can stop.
/// - [checkReplays]: did every replay do the same thing?
/// - [prove]: paired before/after comparison and a plain-English verdict.
/// - [analyzeFrames] and [checkEnvironment]: finding cards (rules R1 to R6,
///   E1 to E3).
library;

export 'src/frames.dart';
export 'src/prove.dart';
export 'src/replay_check.dart';
export 'src/rules.dart';
export 'src/stats.dart';
export 'src/warmup.dart';

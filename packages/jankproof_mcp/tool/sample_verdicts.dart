// Prints sample verdicts and findings so the wording can be reviewed.
// Run: dart run tool/sample_verdicts.dart
import 'package:jankproof_mcp/engine.dart';

import '../test/engine/helpers.dart';

void main() {
  void show(
    String name,
    List<double> b,
    List<double> a, {
    List<double>? raster,
  }) {
    final r = prove(
      recording: recording,
      before: [for (final v in b) run(ui: v)],
      after: [for (final v in a) run(ui: v)],
      budget: budget120,
    );
    print('$name\n  ${r.verdict}\n  ${r.evidence}\n');
  }

  show('still over', List.filled(10, 9.28), List.filled(10, 8.41));
  show('fixed', List.filled(10, 9.28), List.filled(10, 7.5));
  show('headroom', List.filled(10, 5.1), List.filled(10, 4.6));
  show('regressed', List.filled(10, 7.0), List.filled(10, 9.0));
  show('noise', List.filled(10, 8.0), [
    7.9,
    8.1,
    8.05,
    7.95,
    8.0,
    8.1,
    7.9,
    8.05,
    7.95,
    8.0,
  ]);
  show('too few', List.filled(4, 9.0), List.filled(4, 8.0));
  for (final f in analyzeFrames(
    [...steadyFrames(100), ...steadyFrames(40, ui: 12, startMicros: 833300)],
    budget: budget120,
    mode: BuildMode.profile,
  )) {
    print('${f.rule}: ${f.what}\n  Why: ${f.why}\n  Try: ${f.tryNext}\n');
  }
}

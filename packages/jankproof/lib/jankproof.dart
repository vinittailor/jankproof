/// JankProof: find Flutter jank, see why it happens, and prove your fix worked.
///
/// Adding `jankproof` as a dev dependency is enough for the JankProof tab to
/// appear in Flutter DevTools. The app-side API ([JankProof]) is optional and
/// adds screen names, recording and replay, loading detection and leak
/// tracking. Everything is removed from release builds.
library;

export 'src/jankproof.dart' show JankProof;
export 'src/protocol.dart';

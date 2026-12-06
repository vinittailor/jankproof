/// JankProof: find Flutter jank, see why it happens, and prove your fix worked.
///
/// Adding `jankproof` as a dev dependency is enough for the JankProof tab to
/// appear in Flutter DevTools. The app-side API below is optional and adds
/// screen names, recording and replay. Everything is removed from release
/// builds.
library;

/// Version of the protocol between the app-side probe and the DevTools tab.
/// The tab checks it so mismatched versions fail with a clear message.
const int jankProofProtocolVersion = 1;

/// Names shared with the DevTools tab. Changing any of these is a protocol
/// change: bump [jankProofProtocolVersion].
library;

/// Version of the protocol between the app-side probe and the DevTools tab.
/// The tab checks it so mismatched versions fail with a clear message.
const int jankProofProtocolVersion = 1;

/// Service extensions the tab calls. All return a JSON object; failures
/// return `{"ok": false, "error": <code>, "message": <plain English>}`.
abstract final class JankProofExtensions {
  /// Build mode, device, current screen, what the app supports.
  static const info = 'ext.jankproof.info';

  /// Resets the app (when wrapped) and starts recording input.
  static const recordStart = 'ext.jankproof.recordStart';

  /// Stops recording and returns the recording.
  static const recordStop = 'ext.jankproof.recordStop';

  /// Replays a recording and returns the frames and replay trace.
  /// Params: `recording` (JSON), `side` (`before`, `after` or `none`).
  static const replay = 'ext.jankproof.replay';

  /// Objects created on closed screens and never disposed (Debug only).
  static const leaks = 'ext.jankproof.leaks';
}

/// Events the app posts to the VM service `Extension` stream.
abstract final class JankProofEvents {
  /// A batch of frames: `{"frames": [{start, ui, raster, route?}]}`.
  static const frames = 'jankproof.frames';

  /// A screen change: `{"op": push|pop|replace|remove, "route", "at"}`.
  static const route = 'jankproof.route';

  /// A closed screen left objects undisposed: `{"route", "objects"}`.
  static const leaks = 'jankproof.leaks';
}

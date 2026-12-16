// Platforms without dart:io (web): no automatic HTTP tracking, no emulator
// detection. Flutter web targets are out of scope for v0.1.

bool installHttpTracking(void Function() Function() begin) => false;

bool httpTrackingActive() => false;

Future<bool> detectEmulator() async => false;

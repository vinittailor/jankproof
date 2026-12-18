## 0.1.1

- An info button next to the chart's legend and a frame's UI and raster times explains what the UI and raster threads are, and why waiting for an API doesn't slow frames while decoding its reply can.

## 0.1.0

First release.

- `JankProof.wrap`, `JankProof.observer()`, `JankProof.track` and `JankProof.isAfter` for screen names, recording, replay and before/after builds.
- DevTools tab with three views:
  - **Live**: frame chart (scroll, zoom, click a frame), per-screen table, and for a selected frame the app functions that ran during it (file and line) plus "Copy for AI".
  - **Findings**: plain-English cards for jank causes, environment problems and leaks.
  - **Prove**: record an interaction once, replay it before and after in alternating pairs, get a verdict per screen.
- Frame budget picker (60, 90, 120, 144 Hz).
- Nothing from JankProof runs or ships in release builds.

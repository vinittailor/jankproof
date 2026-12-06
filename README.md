# JankProof

Find jank in your Flutter app, see why it happens in plain English, and prove your fix worked by replaying the same interaction before and after. A Flutter DevTools extension.

> **Status: in development.** Not on pub.dev yet.

## Repository layout

| Path | What it is |
| :--- | :--- |
| `packages/jankproof/` | The package published to pub.dev. App-side code in `lib/`, the compiled DevTools tab in `extension/devtools/`. |
| `packages/jankproof_devtools/` | Source of the DevTools tab (Flutter web). Built into the package above. |
| `example/` | Demo app with deliberately janky screens. |
| `docs/` | Roadmap, decisions, project state. |

## Develop

```
flutter pub get                       # at the repo root (pub workspace)
cd packages/jankproof_devtools
dart run devtools_extensions build_and_copy --source=. --dest=../jankproof/extension/devtools
dart run devtools_extensions validate --package=../jankproof
```

## License

MIT

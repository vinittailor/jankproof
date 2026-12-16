# jankproof_devtools

Source of the JankProof tab in Flutter DevTools (Flutter web). This package is never published. It is compiled into [`packages/jankproof`](../jankproof), which is what people install.

| Path | What it is |
| :--- | :--- |
| `lib/main.dart`, `lib/src/ui/session.dart` | Connect to DevTools. The only files that import `devtools_extensions`, which needs a browser. |
| `lib/src/live_controller.dart`, `lib/src/prove_controller.dart` | The logic behind the Live, Findings and Prove views. |
| `lib/src/ui/` | The views, chart and colours. |
| `assets/` | The logo in the tab's header, for light and dark themes. |
| `web/` | Page icon, title and manifest. |
| `test/` | Tests that run without a browser, using `fake_link.dart` in place of a real app. |

The measuring and the wording of results live in [`packages/jankproof_mcp`](../jankproof_mcp), so the tab and the MCP server give the same verdict.

After any change here, rebuild the tab and commit the result. From the repository root:

```bash
(cd packages/jankproof_devtools && dart run devtools_extensions build_and_copy --source=. --dest=../jankproof/extension/devtools && dart run devtools_extensions validate --package=../jankproof)
```

PowerShell commands, tests and how to try the tab in DevTools are in [CONTRIBUTING.md](../../CONTRIBUTING.md).

The icon beside "jankproof" in DevTools' own tab bar is set by `materialIconCodePoint` in `packages/jankproof/extension/devtools/config.yaml`. DevTools only accepts Material icons there, so it can't be the JankProof J.

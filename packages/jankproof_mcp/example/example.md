# Example

In a Flutter app that uses [`jankproof`](https://pub.dev/packages/jankproof):

```yaml
dev_dependencies:
  jankproof_mcp: ^0.1.0
```

Register the server with your assistant, from the app folder:

```
claude mcp add jankproof -- dart run jankproof_mcp
```

Then ask it, for example: "The feed stutters when I scroll. Find the slow code, fix it behind JankProof.isAfter and prove the fix."

Or run the same steps yourself:

```
dart run jankproof_mcp start_app --device <device-id>
dart run jankproof_mcp record --vm-uri <address>
dart run jankproof_mcp slow-frames --vm-uri <address>
dart run jankproof_mcp prove --vm-uri <address>
```

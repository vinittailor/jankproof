# Example

In a Flutter app that uses [`jankproof`](https://pub.dev/packages/jankproof):

```yaml
dev_dependencies:
  jankproof_mcp: ^0.1.0
```

## With an AI assistant

Register the server with your assistant, from the app folder:

```
claude mcp add jankproof -- dart run jankproof_mcp
```

If the assistant starts the server from another folder, point it at the app with `--project <folder>` (or the `JANKPROOF_PROJECT` environment variable):

```
claude mcp add jankproof -- dart run jankproof_mcp --project /path/to/my_app
```

Then ask it, for example: "The feed stutters when I scroll. Find the slow code, fix it behind JankProof.isAfter and prove the fix."

The server starts the app itself (`start_app`) and keeps it running between steps.

## From the command line

Each command runs once and stops any app it started, so for several steps start the app yourself and pass its address. In one terminal:

```
flutter run --profile
```

It prints a line like `A Dart VM Service on ... is available at: http://127.0.0.1:52201/AbCd=/`. In a second terminal, from the app folder:

```
dart run jankproof_mcp record --vm-uri http://127.0.0.1:52201/AbCd=/
dart run jankproof_mcp slow-frames --vm-uri http://127.0.0.1:52201/AbCd=/
dart run jankproof_mcp prove --vm-uri http://127.0.0.1:52201/AbCd=/
```

`record` asks you to use the app and press Enter when you are done. Put your fix behind `if (JankProof.isAfter) { new code } else { old code }`, restart `flutter run --profile` (profile builds can't hot reload), then run `prove` with the new address.

# Security policy

## Supported versions

Security fixes go into the latest minor release of each package (`jankproof` and `jankproof_mcp`). Please update before reporting.

## Reporting a vulnerability

Please **don't open a public issue**. Report it privately through GitHub: [Report a vulnerability](https://github.com/vinittailor/jankproof/security/advisories/new) (Security tab, "Report a vulnerability").

If that link doesn't work for you, open a [public issue](https://github.com/vinittailor/jankproof/issues/new/choose) (any form) that only asks for a private way to report a security problem. Leave out every detail of the problem; the maintainer will reply with a private contact.

Include what you found, how to reproduce it, and the versions involved. You'll get an answer within 7 days, and a fix or a plan within 30 days for confirmed problems. Reporters are credited in the advisory unless they prefer not to be.

## What JankProof can reach

Useful context for judging impact:

- **`jankproof` in your app** registers Dart VM service extensions, reads frame timings, and wraps `dart:io`'s `HttpClient` only to count requests in flight (it doesn't read or change them). It does nothing in release builds: the code is guarded by `kReleaseMode` and removed by the compiler.
- **The DevTools tab** runs inside DevTools and talks only to the app DevTools is connected to.
- **`jankproof_mcp`** runs on the developer's machine, started by an AI assistant. It connects to a local VM service address, can start `flutter run` in the project folder, and writes `.jankproof/recording.json` there. It opens no network ports and sends nothing to any server.

# Releasing

Two packages go to pub.dev from this repository: `jankproof` and `jankproof_mcp`. Each has its own version and changelog. Releases are published by GitHub Actions when a tag is pushed, so no one publishes from a laptop after the first release.

## One-time setup

### GitHub repository settings

1. **Rules for `main`** (Settings, Rules, Rulesets, New branch ruleset; target: default branch):
   - Require a pull request before merging, with 1 approval and review from Code Owners.
   - Require status checks to pass: `Analyze and format`, `Test (ubuntu-latest)`, `Test (windows-latest)`, `Test (macos-latest)`, `DevTools extension is valid`, `Publish dry run`. They appear in the list after CI has run once.
   - Require branches to be up to date before merging.
   - Block force pushes and deletions.
   - Optionally allow the maintainer to bypass, for emergencies.
2. **Tag protection** (another ruleset, target tags `jankproof-v*` and `jankproof_mcp-v*`): restrict creation and deletion to maintainers, so only they can trigger a release.
3. **Environment `pub.dev`** (Settings, Environments, New environment): add yourself as a required reviewer. Every publish then waits for one click of approval.
4. **Security** (Settings, Code security): turn on private vulnerability reporting, Dependabot alerts and Dependabot security updates.
5. **General**: allow squash merging only, and turn on "Automatically delete head branches".

### pub.dev

1. Publish version 0.1.0 of each package once by hand (pub.dev only allows automated publishing for a package that exists):

   ```
   cd packages/jankproof;     flutter pub publish
   cd packages/jankproof_mcp; dart pub publish
   ```

   Pub opens a browser to sign in with your Google account the first time.
2. Optional but recommended: create a [verified publisher](https://dart.dev/tools/pub/verified-publishers) for a domain you own and move both packages to it. The pub.dev page then shows the domain instead of a personal email.
3. For each package, on its pub.dev **Admin** tab, under **Automated publishing**:
   - Enable publishing from GitHub Actions.
   - Repository: `vinittailor/jankproof`.
   - Tag pattern: `jankproof-v{{version}}` (and `jankproof_mcp-v{{version}}` for the other package).
   - Require GitHub Actions environment: `pub.dev`.

## Every release

1. On a branch, update the package's `version:` in `pubspec.yaml` and add a `## <version>` section at the top of its `CHANGELOG.md`. For `jankproof_mcp`, also update `lib/src/version.dart` (a test checks they match).
2. If the DevTools tab changed, rebuild it into `packages/jankproof/extension/devtools/build/` (see CONTRIBUTING.md).
3. Open a pull request. Merge when CI is green and it's reviewed.
4. Tag the merge commit on `main` and push the tag:

   ```
   git checkout main
   git pull
   git tag jankproof-v0.1.1
   git push origin jankproof-v0.1.1
   ```

5. Approve the **Publish** run on the repository's Actions tab. It checks that the tag, `pubspec.yaml` and `CHANGELOG.md` agree, then publishes.
6. Create a GitHub release from the tag with the changelog section as notes.

## Versioning

[Semantic versioning](https://semver.org) as pub.dev applies it: while the version is 0.x, a breaking change bumps the minor number (0.1.0 to 0.2.0) and everything else bumps the patch number.

`jankproof` and the tab speak a protocol version (`supportedProtocol` in `packages/jankproof_mcp/lib/src/vm/link.dart`, and the app side's `protocol.dart`). Change it only when the app side and the tab can no longer understand each other, and release both packages together when you do.

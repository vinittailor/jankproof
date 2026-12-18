# Releasing

Two packages go to pub.dev from this repository: `jankproof` and `jankproof_mcp`. Each has its own version and changelog. Releases are published by GitHub Actions (`.github/workflows/publish.yaml`) when a tag is pushed, so no one publishes from a laptop after the first release.

## One-time setup

Do these in order. Steps 1 to 3 must be done **before the first release tag is pushed**.

### GitHub repository settings

1. **Private vulnerability reporting** (Settings, Security, "Code security" (older UI: "Code security and analysis")):
   - Private vulnerability reporting: **Enable**. `SECURITY.md` and the issue chooser link to it.
   - Dependabot alerts: **Enable**. Dependabot security updates: **Enable**.

2. **Environment `pub.dev`** (Settings, Environments, New environment, name `pub.dev`):
   - Required reviewers: tick the box and add `vinittailor`. Every publish then waits for one click of approval.
   - Deployment branches and tags: choose **Selected branches and tags**, then "Add deployment branch or tag rule", **Ref type: Tag**, pattern `jankproof-v*`. Add a second tag rule with pattern `jankproof_mcp-v*`. Don't add any branch rule.
   - Save.

   Warning: if a tag is pushed before this environment exists, `publish.yaml` refers to `environment: pub.dev` and GitHub creates the environment on the fly **with no reviewers and no tag limits**. If that happens, open the environment and add the settings above before anything else.

3. **Tag ruleset** (Settings, Rules, Rulesets, New ruleset, **New tag ruleset**):
   - Ruleset name: `Release tags`. Enforcement status: **Active**.
   - Bypass list: add the **Repository admin** role (so the maintainer can still push release tags).
   - Target tags: "Add target", "Include by pattern": `jankproof-v*`, then again `jankproof_mcp-v*`.
   - Rules: tick **Restrict creations**, **Restrict updates** and **Restrict deletions**.
   - Create. Only people on the bypass list can now create, move or delete release tags.

4. **Branch ruleset for `main`** (Settings, Rules, Rulesets, New ruleset, **New branch ruleset**):
   - Ruleset name: `main`. Enforcement status: **Active**.
   - Bypass list: optionally add **Repository admin**, for emergencies.
   - Target branches: "Add target", **Include default branch**.
   - Rules:
     - **Restrict deletions** and **Block force pushes**: ticked.
     - **Require a pull request before merging**: ticked. Required approvals: `1`. Tick **Require review from Code Owners**.
     - **Require status checks to pass**: ticked. Tick **Require branches to be up to date before merging**. Add these checks (they appear in the search box after CI has run once, for example on a test pull request):
       - `Analyze and format`
       - `Test (ubuntu-latest)`
       - `Test (windows-latest)`
       - `DevTools extension is valid`
       - `Publish dry run`

       `Test (macos-latest)` still runs on every pull request but is left out of the required list: free macOS runners can wait in a queue for a long time, which would hold up merges.
   - Create.

   With 1 required approval and a single maintainer, the maintainer's own pull requests need the bypass to merge. Either keep **Repository admin** on the bypass list, or set required approvals to `0` until there is a second maintainer.

5. **General** (Settings, General):
   - Description: `Flutter DevTools extension that finds jank, shows the code behind each slow frame, and proves a fix worked by replaying the same interaction before and after. Includes an MCP server so AI coding assistants can do the same.`
   - Website: `https://pub.dev/packages/jankproof`
   - Topics: `flutter`, `dart`, `flutter-devtools`, `devtools-extension`, `flutter-performance`, `performance`, `jank`, `profiling`, `frame-rate`, `performance-testing`, `mcp`, `mcp-server`, `model-context-protocol`, `developer-tools`

   (Description, website and topics are edited with the gear icon next to "About" on the repository's main page.)
   - Pull Requests: allow **squash merging** only (untick merge commits and rebase merging).
   - Tick **Automatically delete head branches**.

6. **Labels** (Issues, Labels): make sure `bug`, `enhancement` and `dependencies` exist (GitHub creates the first two by default; Dependabot uses `dependencies`). `.github/release.yml` sorts pull requests into release-note sections by these labels.

### pub.dev

1. Commit and push everything first: the package READMEs load their banner from `docs/images/` on `main`. Then publish version 0.1.0 of each package once by hand (pub.dev only allows automated publishing for a package that exists). A published version can't be changed or removed later, only retracted. From the repository root:

   ```bash
   (cd packages/jankproof && flutter pub publish)
   (cd packages/jankproof_mcp && dart pub publish)
   ```

   ```powershell
   Push-Location packages/jankproof; flutter pub publish; Pop-Location
   Push-Location packages/jankproof_mcp; dart pub publish; Pop-Location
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
2. If the DevTools tab changed, rebuild it into `packages/jankproof/extension/devtools/build/` (see [CONTRIBUTING.md](../CONTRIBUTING.md)). CI fails if the committed build is out of date.
3. Open a pull request. Merge when CI is green and it's reviewed.
4. Tag the merge commit on `main` and push the tag:

   ```
   git checkout main
   git pull
   git tag jankproof-v0.1.1
   git push origin jankproof-v0.1.1
   ```

5. Approve the **Publish** run on the repository's Actions tab. It checks that the tagged commit is on `main` and that the tag, `pubspec.yaml` and `CHANGELOG.md` agree, runs `flutter analyze --fatal-infos` and the package's tests, then publishes.
6. Create a GitHub release from the tag (Releases, Draft a new release, choose the tag) and press **Generate release notes**. `.github/release.yml` groups the merged pull requests by label (bug fixes, features, dependencies, other). Add the changelog section at the top.

## Changing the Flutter version

CI and publishing use the same Flutter, set as `FLUTTER_VERSION` at the top of both `.github/workflows/ci.yaml` and `.github/workflows/publish.yaml`. Change both in the same pull request, together with the SDK-pinned test packages listed in `.github/dependabot.yml`, and rebuild the DevTools tab with the new version.

## Versioning

[Semantic versioning](https://semver.org) as pub.dev applies it: while the version is 0.x, a breaking change bumps the minor number (0.1.0 to 0.2.0) and everything else bumps the patch number.

`jankproof` and the tab speak a protocol version (`supportedProtocol` in `packages/jankproof_mcp/lib/src/vm/link.dart`, and the app side's `protocol.dart`). Change it only when the app side and the tab can no longer understand each other, and release both packages together when you do.

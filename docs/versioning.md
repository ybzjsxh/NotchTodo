# Version Management

## One version across platforms

macOS, iOS and iPadOS share the same product version and build number, with a single release record; the CHANGELOG notes the actual change for each platform. A macOS-only change can still ship as a new unified version; iOS features don't have to change at the same time.

The single source of truth is `Config/Version.xcconfig`, referenced by both targets' Debug and Release configurations. Do not override the version in an Xcode target or in the project generation script. Regenerating the project won't reset the version.

## Version rules

| Change type | Where to increment | Example from the current version |
| --- | --- | --- |
| Small fixes, UX polish, patches | PATCH, third digit | 0.0.2 → 0.0.3 |
| Regular feature release | MINOR, second digit, reset PATCH | 0.0.2 → 0.1.0 |
| Breaking change | MAJOR, first digit, reset the rest | 0.0.2 → 1.0.0 |

Breaking changes include incompatible data formats, incompatible import/export interfaces, cross-device sync protocols or changes to core usage. Even when the first digit is 0, follow these rules; don't invoke a "0.x may break compatibility freely" exception.

`CURRENT_PROJECT_VERSION` is the shared, monotonically increasing integer build number, incremented with every version bump; redistributing a build of the same version may increment only the build number. Ordinary local builds don't change it automatically.

```sh
python3 scripts/version.py show
python3 scripts/version.py show --build
python3 scripts/version.py bump patch --dry-run
python3 scripts/version.py bump minor
python3 scripts/version.py bump major
python3 scripts/version.py bump build
```

The last three bump commands are examples for different scenarios; don't run them in sequence. The version script only edits configuration; it doesn't commit, tag or release automatically.

## Git and releases

- Annotated tag `v0.0.2` is created from the first real snapshot.
- `0.0.1` records historical delivery only; no Git tag is fabricated for it because there is no corresponding historical commit.
- Subsequent feature development can use branches, committed as meaningful, focused changes; merge back to `main` when done.
- When delivering a version, first update the version and both changelogs (`CHANGELOG.md` and `CHANGELOG.zh-CN.md`), complete build verification, then commit and create an annotated `vX.Y.Z` tag. Released tags are never moved or overwritten.
- After the release commit and tag are done, if the current branch isn't `main`, merge that branch back into `main` so `main` always reflects the latest released state, then return to the feature branch to continue.
- Build artifacts, personal Xcode configuration and runtime data aren't committed; third-party rendering assets and licenses are version-controlled.
- Local Git commits and tags are not a remote release; push the branch and tag and create the GitHub Release separately (see [GitHub Releases](#github-releases)).

## Packaging

```sh
./scripts/build-dmg.sh
```

The script builds the macOS Release universal version, verifies the app's version, build number and architectures, and produces `build/dmg/NotchTodo-X.Y.Z-macOS.dmg`. The Applications shortcut inside the DMG supports drag-and-drop installation. The default artifact is ad-hoc signed and suitable for trial use.

Formal distribution requires a Developer ID Application signing certificate and its private key in the keychain, plus notarization credentials stored in the keychain via `xcrun notarytool store-credentials`. Replace the values below with the actual signing identity and profile name. The script signs the app and the DMG, waits for Apple notarization and attaches the notarization ticket.

```sh
NOTCHTODO_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
NOTCHTODO_NOTARY_PROFILE='notchtodo-notary' \
./scripts/build-dmg.sh
```

See [Apple's macOS packaging and distribution guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) and [customizing the notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

`./scripts/package.sh` produces `build/demo/NotchTodo-X.Y.Z-macOS.zip` and updates `NotchTodo-demo.zip`. For iOS, `./scripts/build.sh ios` builds the simulator version and `./scripts/run-ios.sh` builds and runs it in a simulator in one step; `./scripts/run-ios-device.sh` builds, installs and launches on a connected iPhone or iPad in one step. Installing on any real device still requires your own development team and bundle ID configured in `.env`.

## GitHub Releases

Pushing a `v*` tag triggers the `Release` workflow in `.github/workflows/release.yml`; the same workflow can be started manually from the Actions tab with an existing tag when a run needs to be retried without moving the tag. On a `macos-26-intel` runner it checks out the tag, runs `./scripts/build-dmg.sh`, and creates a GitHub Release for the tag with `NotchTodo-X.Y.Z-macOS.dmg` attached. The release notes are taken from the matching `CHANGELOG.md` section; when that section is missing, GitHub-generated notes are used instead.

The workflow has no Developer ID certificate or notarization credentials, so its DMG is ad-hoc signed like a local build, and the repository's built-in `GITHUB_TOKEN` creates the release. Re-running the workflow for a tag that already has a release replaces the attached DMG.

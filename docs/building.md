# Building and testing

NotchTodo is a macOS app and an iOS / iPadOS app that share `NotchTodo/Core`, `NotchTodo/Views` and `NotchTodo/Resources`. The repository ships placeholder identifiers only; configure your own before signing, syncing or running on a device.

## Identifiers and signing

1. Copy the template and fill in your bundle ID, ten-character team ID and CloudKit container: `cp .env.example .env`. `.env` is ignored by Git.
2. Run `python3 scripts/local_config.py write` (or any build script) to generate `Config/Local.xcconfig`. That file is also not committed and is read by the Xcode project.

The Live Activity extension uses `<bundle-id>.liveactivity` by default and the CloudKit container defaults to `iCloud.<bundle-id>`; both can be overridden in `.env`.

App Store distribution, iCloud sync and real-device installs need your own development team, bundle identifier and CloudKit container; nothing is preconfigured. No device names or UDIDs are stored in the repository.

## Requirements

- Xcode 26.3 or later and macOS 14 or later.
- The Swift 6.2 toolchain for the native preview. The first build downloads Swift packages; the app runs offline afterwards.
- The default preview uses SwiftUI, MarkdownView and SwiftMath to render body text, tables, formulas and checkable subtasks natively. Complex formulas can switch to the bundled WebKit / KaTeX compatibility preview under Preview Options in the detail view.

## Mac

Build and run from source:

```sh
./scripts/run.sh
```

Run the built app with demo data:

```sh
open -n build/mac/Build/Products/Debug/NotchTodo.app --args --demo
```

`--demo` expands the panel and opens the full window; it only adds sample items when there are no active to-dos. A normal launch doesn't add samples automatically.

Opening the same version and build again makes macOS bring the running NotchTodo forward and show the full window. Launching a different version or build waits for the original instance to quit normally, then starts the newly opened one.

Build the release DMG with `./scripts/build-dmg.sh`; see [Version management](versioning.md#packaging) for signing and notarization.

## iOS and iPadOS

Open `NotchTodo.xcodeproj`, select the `NotchTodo-iOS` scheme and a target simulator, then Run. Minimum iOS / iPadOS 17.

Build and run in a simulator with one command; it reuses a booted simulator by default, and you can also pass a simulator name or UDID:

```sh
./scripts/run-ios.sh
./scripts/run-ios.sh "iPhone 17 Pro"
```

Build the simulator version only:

```sh
./scripts/build.sh ios
```

Running on a real device requires your own development team, selected for both the iOS app and the Live Activity extension in Signing & Capabilities, and the extension's bundle ID must begin with the app's bundle ID plus a period (see [Identifiers and signing](#identifiers-and-signing)). Use `./scripts/run-ios-device.sh` to build, install and launch on a connected device; it uses the unique connected device unless you pass its name or UDID.

## Tests

```sh
./scripts/test.sh
```

`test.sh` compiles `NotchTodo/Core` with the runner in `Tests/NotchTodoCoreTests` and runs the core test suite: persistence, ordering, completion log, focus timing, images and storage, settings, localization, accent contrast, CloudKit sync payloads and WebDAV checks. It needs no developer membership.

Preview rendering tests:

```sh
zsh scripts/test-preview.sh
```

WebDAV sync tests:

```sh
python3 scripts/test-webdav.py
python3 scripts/test-webdav-cross.py
```

`test-webdav.py` starts a temporary Apache WebDAV service listening only on the loopback address and verifies real HTTP sync with two separate SQLite databases. The server and test directory are cleaned up afterwards.

`test-webdav-cross.py` goes further and verifies both UIs: the script copies the current source to `build/webdav-cross/`, adds only a test probe, builds a macOS app and an iOS simulator app, points them at the same local WebDAV directory, and performs one add, edit and delete in each direction, then checks the peer's data, completion state and deletion state. Each action usually waits one sync polling cycle; the first run builds both targets and takes about 8 minutes. It shuts down the apps, uninstalls the QA builds and cleans the temporary directory; `--device` selects a simulator, and `--keep` keeps the build copy for investigation.
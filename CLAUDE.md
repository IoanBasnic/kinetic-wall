# KineticWall: live wallpaper app for macOS

Native macOS live wallpaper app (Swift, SwiftUI, AppKit, AVFoundation, Metal), open source under the MIT license. The brief calls it `LiveWall`; `KineticWall` is the final name.

## Start of every session

1. Read `docs/STATUS.md`: next step, known issues, open questions, decisions.
2. Read the current part of `docs/ROADMAP.md`.
3. Look up facts in `docs/FINDINGS.md` before researching something again.
4. `docs/BRIEF.md` is the owner's original specification. It wins if another document disagrees, unless `docs/STATUS.md` records a later decision by the owner.

## End of every session, and after every finished task

Tick tasks in `docs/ROADMAP.md` and update `docs/STATUS.md`. Add new verified facts to `docs/FINDINGS.md` with how they were checked.

## Rules from the brief

- Before a commit: build, run the tests, and list what only a person can check. Publishing anything needs the owner's OK.
- Never say something works unless it was built and run. Say what could not be verified.
- Don't invent APIs. Check the SDK headers or Apple's documentation.
- Free and open source: no payments, trials or locked features. Keep credentials and personal data out of the repo.
- No third-party dependencies without asking.
- Ask before changing anything in `~/Library/Application Support/com.apple.wallpaper`, writing `com.apple.wallpaper*` defaults, or restarting a system process such as `WallpaperAgent`.
- No force unwraps outside tests. No analytics, accounts or update checks.
- **Only connectors use the network, and only through `Web`.** Before the user adds one, the app makes no request at all. What was downloaded works without the internet.
- Explain a Swift or Mac concept in `docs/CONCEPTS.md` when it first appears, in terms that web developers know.
- All artwork, scenes and texts are our own. Never copy from another app, and don't mention other apps in the code.

## Build, test, run

The identifier of the app is `APP_IDENTIFIER` in the project settings (`local.kineticwall`). Settings, the login item and the choice in System Settings belong to it.

`xcode-select` points at the Command Line Tools, so `xcodebuild` needs this first:

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

```bash
xcodebuild build -project KineticWall.xcodeproj -scheme KineticWall -destination 'platform=macOS'
```

```bash
xcodebuild test -project KineticWall.xcodeproj -scheme KineticWall -destination 'platform=macOS' -derivedDataPath <a scratch folder> APP_IDENTIFIER=test.kineticwall.trial "LOCK_SCREEN_FOLDER=Library/Application Support/KineticWall Trial/LockScreen"
```

- **Every build registers the Lock Screen extension with macOS**, which may then start this copy instead of the owner's. So give each test or trial build the identifier, the folder and the build folder from the test command, and unregister it afterwards: `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u <path>/KineticWall.app`.
- Limit a run with `-only-testing:KineticWallTests/OnScreen/WallpaperEngineTests`. A single test needs its parentheses: `…/WallpaperEngineTests/name()`. The full suite takes about 90 seconds.
- `PlaybackTests` and `LockScreenSurfacesTests` record the screen and measure timing. They are skipped on a locked or sleeping Mac, and no other test run may record at the same time.
- With a full-screen app in front, nine tests of the suite `OnScreen` fail, because nobody can see their windows. Leave them out with `-skip-testing:KineticWallTests/OnScreen`, and run them later.
- `./Scripts/pictures/make.sh` makes the pictures of the README and takes about three minutes. It needs Google Chrome and Node. With `WORK=<a scratch folder>`, one step can be repeated: `landscapes`, `interface` or `scenes`.
- `./Scripts/make-test-videos.sh` writes two numbered 4K clips to `TestMedia/` (ignored by git).
- Never try things out in the owner's real library. Debug builds take another one: `open -n <path>/KineticWall.app --args -libraryFolder /tmp/trial -videos '("/path/a.mov", "/path/b.mov")'`. `-videos` adds the clips and shows the first one. Copy them out of Desktop first, or macOS asks the owner for permission.
- `-libraryFolder` does not separate the settings. The identifier `test.kineticwall.trial` does.
- **A release build always opens the real library.** To try one, give it a home folder of its own: `open -n --env CFFIXED_USER_HOME=<scratch folder> <path>/KineticWall.app`.
- `./Scripts/make-dmg.sh` builds the app with its real identifier and puts a DMG into `dist/` (ignored by git). Only publish what this script made: other builds contain your folders, and with them your user name. `Scripts/dmg-window.swift` arranges its window.
- The engine logs every change of playback with its reason: `/usr/bin/log show --last 5m --predicate 'category == "engine"'`. The library uses the category `library`, playlists use `playlists`, connectors and downloads use `connectors`, the Lock Screen and its extension use `lockscreen`.
- The owner may be using the Mac. Never close a copy of the app you didn't start: stop yours by its process ID.

## Code

- The project file is `KineticWall.xcodeproj/project.xcproj` (JSON), not `project.pbxproj`. Files added under `KineticWall/` and `KineticWallTests/` join their targets automatically. Change targets, build phases and settings with `xcrun xcodeproj`.
- Only `WallpaperEngine` creates wallpaper windows and their renderers. The interface asks `Desktop` to show a wallpaper or playlist. In the main window, only `WallpaperPreview`, `EditPreview` (Creator) and `RemotePreview` (connectors) show moving pictures.
- A wallpaper can be set for the desktop, the Lock Screen, or both. Everything that offers this calls `Desktop.use(_:for:_:)`, so that it means the same everywhere: "Set Desktop" never changes the Lock Screen. Without a choice of its own, the Lock Screen follows the desktop.
- A connector is a type that conforms to `Connector` and has a case in `Service`. The names of these cases are stored and must never change. `docs/CONNECTORS.md` explains how to add one. Read the terms of a service first.
- Keys are only in the keychain, all in one entry, and only `Connections` reads them. Never log or store an address that can contain a key or a signature.
- `Downloads` brings files into the library, and `Browser` holds what was found in a connector. Both live longer than their pages.
- The tour and the info button of each page share their words, in `Guide.swift`. Change them when a page changes, and the pictures of the README when it looks different: `./Scripts/pictures/make.sh` makes all of them again, with a pretend library and never with a real one.
- On the Mac, a page that opens in a `NavigationStack` covers everything around the stack. What belongs on every page goes into each of them, see `withActivityBar` in `MainWindow`.
- A player never plays a sound track, not even a muted one. Muted sound still keeps the Mac from going to sleep.
- A wallpaper is a video or a scene. `WallpaperRenderers` picks the renderer by the file name. The raw values of `WallpaperScene` are stored in libraries and must never change.
- Don't add `.metal` files: Xcode has no Metal compiler here, and the build would fail. Shaders are strings in `Renderers/Scenes`, compiled when they are first used.
- A scene is a pure function of `SceneMoment` (size, pointer, time). Its movements must repeat after `WallpaperScene.loop` seconds: use `turns(now, n)` with whole numbers. The tests check it.
- `Library` is the only type that changes the library folder. Heavy work there is `@concurrent`; models stay on the main actor.
- Changing `Wallpaper` or `Playlist` changes the database: add a version and a stage in `LibrarySchema.swift`. Never replace the files `Library-v1.store` to `Library-v3.store` in the tests; store a new one for the new version.
- `PlaylistPlan` decides when a playlist changes, and is pure logic. `Desktop.update()` can be called at any time and brings everything up to date; call it instead of adding special cases for sleep or clock changes.
- `VideoEdit` decides which frames and which part of the picture the Creator uses, and is pure logic. `EditedVideo` turns it into pictures for both the preview and the export, so that they can't differ.
- In a `Picker`, the closure of a `ForEach` must not use `self`: SwiftUI can keep the entries, and then everything behind the selection stays in memory. See `TraitPicker`. Free large things in `onDisappear` instead of relying on `deinit`.
- Keep `WallpaperTile` light and measure scrolling with 1,000 items after changing it. The figures are in `docs/FINDINGS.md`.
- Everything has to work with the keyboard and VoiceOver too. Both grids use `SelectableGrid`, where the arrow keys move a selection. A page with text fields needs a `defaultFocus` elsewhere, or the next key overwrites a title.
- The icon is `KineticWall/AppIcon.icon`, made for Icon Composer.
- `PlaybackPolicy` decides whether to play, reduce or pause, also on the Lock Screen. Add new reasons there, with a test, not in the engine or renderers.
- `LockScreenExtension/` belongs to both targets, except `LockScreenExtension.swift`. The extension also gets `PlaybackPolicy.swift` and `PowerSource.swift`, so these must not need the rest of the app. Read `docs/LOCK-SCREEN.md` before changing anything there.
- Everything undocumented about the Lock Screen stays behind `LockScreenProvider`. If Apple's interface differs, the feature switches itself off: `WallpaperInterface` checks that.
- A stand-in can't show everything. After changing how the extension talks to macOS, build a trial copy, wait about a minute, and read the log: macOS starts the extension by itself. If it stays silent, take a fresh identifier: macOS remembers the first place of each one.
- In tests, use `PretendDesk` (engine), `TemporaryLibrary` or `PretendMac` (both together, with a `FakeClock`), `PretendAgent` (macOS asking the extension), `PretendWeb` and `PretendKeychain` (connectors), `LocalServer` (real requests that stay on this Mac) and `TemporaryDefaults`. Otherwise the owner's windows, library and settings affect the result.
- Tests that open wallpaper windows belong in an extension of the `OnScreen` suite, which runs them one at a time.
- `docs/CONCEPTS.md` lists the Swift and Mac concepts that were explained already.

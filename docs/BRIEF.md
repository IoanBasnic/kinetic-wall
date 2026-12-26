# Project: a native live wallpaper app for macOS

> This is the original specification from December 2026. [STATUS.md](STATUS.md) lists the decisions that replaced parts of it: the app is free and open source, there is no community library, and only connectors use the network.

You are a senior macOS engineer. Build this app with me, one phase at a time, in the current directory.

The goal is a complete live wallpaper app: videos, playlists, a creator, animated scenes and the Lock Screen. Do not copy the name, logo, icon, artwork, text or wallpapers of any other app. The working name is `LiveWall`; keep it in one constant so I can rename it.

## How to work

1. Before writing code, inspect the repo and run `sw_vers`, `xcodebuild -version` and `swift --version`. Tell me if anything below doesn't fit this machine.
2. Do one phase at a time. At the end of each phase: build, run the tests, list what I should check by hand, then stop and wait for my OK.
3. Never say something works unless you built it and ran it. Say plainly what you could not verify.
4. Do not invent APIs. If you are unsure that an API exists, check the SDK headers or Apple's documentation first.
5. Commit after each approved phase. No third-party dependencies without asking me.
6. Ask before running anything that changes files in `~/Library/Application Support/com.apple.wallpaper` or restarts a system process.

I am an experienced web developer (Laravel, JavaScript) but new to Swift. Briefly explain Swift and AppKit concepts the first time they appear.

## Technology

- Swift, native frameworks only. No Electron, no Catalyst.
- Apple silicon. My Mac runs macOS 27; set the deployment target to macOS 26 and use an Xcode version with the macOS 27 SDK.
- **SwiftUI** for all interface: main window, settings, menu bar menu, onboarding, editor.
- **AppKit** only where SwiftUI cannot do the job: the desktop-level windows.
- **AVFoundation** for playback, thumbnails and transcoding. **Metal** for animated and interactive scenes.
- **SwiftData** for the library and playlists. **CloudKit** public database for the community library.
- `SMAppService` for launch at login. `os.Logger` for logging.
- App Sandbox off, Hardened Runtime on. The Lock Screen work needs access to system wallpaper files, so plan for Developer ID signing and notarization, not the Mac App Store.

## Architecture

Keep these modules separate. The UI never talks to a player or window directly.

| Module | Responsibility |
|---|---|
| `App` | SwiftUI scenes, navigation, `MenuBarExtra`, settings |
| `WallpaperEngine` | One window and one renderer per display; the only owner of playback |
| `Renderers` | `WallpaperRenderer` protocol with video and Metal implementations |
| `PlaybackPolicy` | Pure logic: takes system state, returns play, pause or reduced quality |
| `Library` | Import, metadata, thumbnails, file storage, favorites, search |
| `Playlists` | Schedules, shuffle, mood switching |
| `LockScreen` | `LockScreenProvider` protocol; all private or undocumented behavior stays here |
| `Community` | CloudKit browse, download, submit, report |

Store media in `~/Library/Application Support/LiveWall/`.

## Phases

### Phase 1: Desktop engine
- Xcode project with app and unit test targets.
- One borderless `NSWindow` per `NSScreen`, at `CGWindowLevelForKey(.desktopWindow)`: above the system wallpaper, below desktop icons.
- `ignoresMouseEvents = true`; collection behavior `.canJoinAllSpaces`, `.stationary`, `.ignoresCycle`.
- `AVQueuePlayer` + `AVPlayerLooper` + `AVPlayerLayer`, muted, aspect fill, with `preventsDisplaySleepDuringVideoPlayback = false`.
- Handle displays being connected, removed, rearranged or resized, plus sleep and wake.
- Identify displays by a stable UUID (`CGDisplayCreateUUIDFromDisplayID`), not by array index.
- Menu bar item: pause/resume, next, open app, quit.

**Done when:** a 4K video loops without a visible gap on every display and Space, desktop icons stay clickable, and changing displays leaves no stray windows.

### Phase 2: Power and performance
- Pause when the wallpaper is fully covered (`occlusionState`), an app is fullscreen, the display sleeps or the screen is locked.
- Options for battery: keep playing, reduce quality, or pause. Respect Low Power Mode and thermal state.
- Share decoding when displays mirror the same video, if measurement shows a benefit.
- Unit test every `PlaybackPolicy` combination.

**Done when:** a 4K HEVC video uses about 3% CPU or less in Activity Monitor (per-core scale) on Apple silicon, near 0% when covered, and memory is stable after one hour. Report measured numbers.

### Phase 3: Library and main window
- `NavigationSplitView` with Discover, Browse, Library, Favorites, Playlists and Creator.
- Fast thumbnail grid with video preview on hover; detail view with Set Wallpaper.
- Import MP4 and MOV by file picker and drag and drop. Reject unreadable files with a clear message.
- Metadata: title, creator, style, color, mood, resolution, duration. Extract the dominant color automatically.
- Search with combined filters: style, color, mood, resolution, creator.
- Display picker: mirror one wallpaper or set a different one per display. Restore choices after relaunch.
- Settings: launch at login, battery behavior, storage used, clear cache.

**Done when:** a library of 1,000 items scrolls smoothly and all choices survive a restart.

### Phase 4: Playlists
- Create, reorder and edit playlists; assign them per display.
- Change by interval, time of day, or shuffle without immediate repeats.
- Mood playlists: pick items matching a chosen mood tag.
- Crossfade between wallpapers.
- Correct behavior after sleep, time zone changes and daylight saving. Unit test with an injected clock.

### Phase 5: Creator
- Make a wallpaper from my own video: trim, crop and position, loop point, optional crossfaded loop, speed.
- Export HEVC with hardware encoding, up to 4K, with progress and cancel.
- Add title, tags and thumbnail, then save to the library.

### Phase 6: Animated and interactive scenes
- Metal renderer using the same `WallpaperRenderer` protocol.
- Three original scenes, for example a gradient flow, particles and rain.
- Interactive scenes react to pointer position while clicks still reach the desktop. Avoid requiring Accessibility permission; tell me if that is impossible.
- Frame rate cap, lower on battery. Same pause rules as video.

### Phase 7: Lock Screen (experimental)
I know of no public API for custom Lock Screen video. Start with a written investigation and **no code**.

Study these MIT-licensed projects, reading their source and docs:
- https://github.com/kageroumado/phosphene: a wallpaper extension using the private `WallpaperExtensionKit`, macOS 26+. Read `REFERENCE.md` and `PLAYBACK-STATE.md`.
- https://github.com/Raunik2/LivePaper: adds videos to the system aerials folder and restarts `WallpaperAgent`, macOS 26+.

My Mac runs macOS 27, and both projects were written for macOS 26. First check their recent commits and open issues for macOS 27 reports, then verify on this Mac that the private framework, the aerials folder and its file formats still match what they expect.

Compare reliability, signing needs, supported macOS versions, and what happens after an update. Recommend one and wait for my decision. Then:
- Implement it behind `LockScreenProvider`, off by default and labeled experimental.
- Check the macOS version and expected file formats first; on any mismatch, disable the feature rather than guess.
- Back up every system file before changing it, write atomically, and provide a working Restore Original button.
- Never modify Apple's own videos and never require SIP to be disabled.
- If you reuse code, keep the MIT copyright notice in an Acknowledgements screen.

**Done when:** the video plays on the Lock Screen across ten lock/unlock cycles and a reboot, and Restore returns the Mac to its earlier state.

### Phase 8: Community and Discover
Requires a paid Apple Developer account. Confirm that I have one first.
- CloudKit public database: browse, search, paginate and download with resume, without sign-in.
- Submitting uses the Mac's iCloud account. Submissions stay hidden until approved.
- Report button, basic moderation tool for me, and a statement of rights when submitting.
- Curated collections on Discover, editable without an app update.
- Before building, estimate CloudKit storage and transfer limits for 4K video and tell me if another host is better.

### Phase 9: Release
- App icon, onboarding, empty and error states, VoiceOver labels, keyboard navigation, Reduce Motion, light and dark mode.
- Developer ID signing, notarization and a DMG through one script. Never put credentials in the repo.
- Ask me whether I want automatic updates or paid licensing before building either.

## Rules for the whole project

- Use modern Swift concurrency; UI and windows on the main actor; no blocking work there.
- No force unwraps outside tests. Show users readable errors.
- Clean up observers, players and windows; check for leaks when switching wallpapers 100 times.
- No analytics or network requests before Phase 8.

## Start now

Do step 1 of "How to work", then give me: your concerns about this plan, the proposed file tree, and the Phase 1 task list. Wait for my OK before writing code.

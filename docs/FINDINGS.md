# Findings

Facts checked since 2026-12-24, during planning and in each phase. Each says how it was checked, because several depend on undocumented macOS behavior and can change with an update.

- **Ran**: executed on this Mac.
- **Header**: read in the macOS 27.3 SDK.
- **Source**: read in another project's code or documentation; not reproduced here.

## This Mac

| Item | Value |
|---|---|
| macOS | 27.3.1 (26C91), SIP enabled |
| Hardware | Apple M5, 16 GB, one built-in display at 60 Hz |
| Xcode | 27.3 (27C47), macOS 27.3 SDK, Swift 6.4.4 |
| Active developer directory | Command Line Tools with the older 26.4 SDK and Swift 6.3. Plain `xcodebuild` fails; set `DEVELOPER_DIR` |
| Signing identities | None |
| Free disk space | 138 GB |
| `ffmpeg` | Not installed |

## The project file

- `project.xcproj` is JSON with trailing commas. After editing it, run `xcrun xcprojformatter --update KineticWall.xcodeproj` (Ran).
- A unit test target needs `"product-type": "bundle.unit-test"`, `"test-host-target"`, `"dependencies": ["KineticWall"]`, and the `TEST_HOST` and `BUNDLE_LOADER` settings (Ran).
- `SWIFT_DEFAULT_ACTOR_ISOLATION` is `MainActor` in the app: code runs on the main thread unless marked otherwise. The test target does not set it.
- Builds are signed ad hoc, so macOS treats each new build as a new app and asks for folder permissions again.

## Desktop windows and playback (Phase 1)

- Window layers on this Mac (Ran):

| Layer | Owner |
|---|---|
| -2147483601 | Desktop widgets |
| -2147483603 | Finder desktop icons (`desktopIconWindow`) |
| **-2147483623** | **`desktopWindow`, where our window goes** |
| -2147483624 | WindowManager |
| -2147483626 | A full-screen Window Server window, probably the system wallpaper |

  The planned level therefore sits above the system layers and below icons and widgets.
- `CGDisplayCreateUUIDFromDisplayID` is declared in ColorSync, and `import AppKit` is enough to use it (Header, Ran).
- **Muting is not enough (Ran).** A muted clip with a sound track made macOS hold a `PreventUserIdleSystemSleep` lock for the app, so the Mac would not go to sleep. If the sound outlasts the picture, the last frame also freezes: 0.4 s per loop in the test. Playing a composition with only the picture track fixes both.
- **The loop (Ran).** Apple's header says `AVPlayerLooper` is "not guaranteed to be gapless". On its own it held the last frame about 50 ms instead of 33, and in 2 of 14 starts on a busy Mac every loop skipped a frame. Repeating the clip inside one `AVMutableComposition` fixes both: 14 of 14 loops held the last frame 32 to 34 ms, also on a busy Mac, at the same cost.
- **Windows (Ran).** Windows hide with ⌘H unless `canHide` is false. AppKit counts the wallpaper as an open window, so the app must reopen its main window itself when the Dock icon is clicked.
- `AVAssetTrack` refers to its asset weakly. Keep the asset alive while using the track, or AVFoundation fails with error -12780 (Ran).
- `NSWorkspace` has typed sleep and wake notifications from macOS 26. The typed one for screen changes needs macOS 27 (Header).
- macOS asks for permission when the app opens a file in Desktop by path, and the load waits for the answer (Ran). Files chosen in the file picker should not trigger this; not tested.
- One `AVQueuePlayer` can feed the windows of several displays, so mirroring needs one decode (Source: Loomwall).

## Testing and debugging

- An app can record its own windows with ScreenCaptureKit without the screen recording permission, through `SCShareableContent.currentProcess` (Ran). `WindowRecorder` uses this to read frame numbers from the screen.
- `NSHostingMenu` builds the SwiftUI menu without showing it, so tests can read and trigger its items (Ran). Do not click the real menu bar item from a test: the menu opens on screen and blocks the test process.
- The test process keeps closed windows alive until the run ends. Count visible windows, and look for leaks in a normally running app (Ran).
- `log` is a zsh built-in. Use `/usr/bin/log show` to read the system log.
- ScreenCaptureKit fails when two test programs record at the same time, or hangs until one of them ends (Ran).

## Power (Phase 2)

Measured on the M5 with a 27 Mbps 4K clip at 30 frames per second, optimized build. CPU is per core, as in Activity Monitor.

| State | App | Its decoder process |
|---|---|---|
| Playing | 1.5% | 1.6% |
| Playing on two displays (pretend) | 1.7% | 1.6% |
| Reduced quality | 1.8% | 1.8% |
| Covered by windows | 0.1% | 0% |
| Paused by the user | 0.02% | 0% |

**Drawing costs more than playing (Ran).** While the wallpaper is visible, macOS draws every frame. That shows up under WindowServer and the graphics chip, not under KineticWall:

| Visible wallpaper | Graphics chip | WindowServer |
|---|---|---|
| 4K, 30 frames per second | +175 to 225 mW | +8 to 16% |
| 1080p, 30 frames per second | +180 to 255 mW | +10% |
| 4K limited to 15 frames per second | +135 mW | +7% |
| 1080p file, 15 frames per second | +110 to 125 mW | +3 to 6% |

- The frame rate matters most. At the same rate, a smaller picture saves little. Limiting frames live costs the app about 0.3% CPU and needs no extra files.
- These figures come from a nearly transparent overlay, because other windows covered the desktop. A normal wallpaper may cost somewhat less. The energy of the video decoder chip can't be read without `sudo`.
- `preferredMaximumResolution` applies only to HTTP Live Streaming, and `preferredPeakBitRate` limits network use (Header). Neither does anything for local files.

**Memory over time (Ran, 2026-12-25).** No trend:

| What | Time | Memory |
|---|---|---|
| A 4K video, playing | 61 minutes | 46.4 MB at first, once 8 MB more in the fifth minute, then between 55 and 57 MB until the end |
| A 4K video, then locked and asleep | 24 minutes, then two and a half hours | 44.0 MB at first and afterwards |
| A new wallpaper every two seconds, videos and scenes in turn | 12 minutes, 358 changes | 52.4 MB at first, 56.7 MB at the end. 95 to 101 MB while a scene was visible |

| Run | Minute 5 | 10 | 15 | 20 | Lowest to highest |
|---|---|---|---|---|---|
| Playing 4K | 17.6 MB | 16.9 | 17.9 | 17.8 | 16.7 to 18.4 MB |
| A change every 1.5 s | 35.7 MB | 40.1 | 40.1 | 40.0 | 16.7 to 48.8 MB |

**Covered displays (Ran):**
- `occlusionState` still says visible when windows cover the whole desktop, probably because many are slightly see-through. Behind a full-screen app it should say hidden; not tested.
- `CGWindowListCopyWindowInfo` gives window positions without permission. During Show Desktop the positions really change, and the coverage drops to 0% within 0.4 s.
- Looking up every running app costs over 4 ms if done twice a second, as much energy as playing the video. Remembering which apps are normal ones brings a check down to 0.5 ms.

**Changing the frame limit (Ran):** setting `videoComposition` during playback can flash a wrong frame. Pausing, setting it and seeking to the same position had none in 12 changes. The property returns a copy, so comparing it with `===` fails. For a composition, `AVVideoComposition.Configuration(for:)` ignores the rotation of the video unless `naturalSize` is set.

**Events:**
- `NSApplication` may hold back distributed notifications while the app is inactive (Header). `ScreenLock` asks for immediate delivery. In a test between two processes both kinds arrived after 10 ms.
- `IOPSNotificationCreateRunLoopSource` fires about once a minute while charging (Ran) and covers plugging in and out (Header). The signal for plugging can't be faked, because macOS blocks it for normal users. An app can send a message to its own port instead, which takes the same way to the callback (`PowerSourceTests`).
- I found no public notification for the screen being locked.

**How it was measured:** `proc_pid_rusage` for CPU and energy of our processes, `ps` for WindowServer, and the private IOReport library for the graphics chip. IOReport was only used in throwaway tools, never in the app.

Published measurements to compare with (Source: Loomwall, M4 Pro, macOS 27.2.1): about 0.55 to 0.6 W while playing, and no measurable gain from re-encoding.

## Library and main window (Phase 3)

Measured on the M5 on battery, optimized build, with 1,000 videos in the library. The window scrolled by program, so a real trackpad may differ slightly. "Late" means a frame took longer than 25 ms instead of 16.7.

**Scrolling (Ran):**

| Version of the grid | Late frames, normal window | Late frames, full-screen window |
|---|---|---|
| `NavigationLink` around each tile | 8.1% | not measured |
| Same tile with a tap instead | 0 to 0.6% | 5.7% |
| Pictures loaded ahead, larger tiles (now) | 0 to 0.3% | 0 to 0.3% |
| Now, with a 4K wallpaper playing | not measured | 0% |

- Every new row costs work twice: when its tiles are built, and again when their pictures arrive. Pictures that are already in memory save the second round. That made the biggest difference in a full-screen window.
- A context menu on every tile costs nothing measurable. A button on every tile does.
- `List` with rows of tiles (14% late) and `NSCollectionView` with SwiftUI cells (15% late) were slower than `LazyVGrid` with the same tile (5%).
- Faster scrolling, up to 20,000 points per second, was no worse.

**Other times (Ran):**
- Adding 1,000 files takes 6.4 s with 3.5% late frames. Inserting them one by one made 70 to 83% of the frames late, because every insert makes `@Query` look at the whole library again. Now they are inserted in groups, once a second.
- Searching 1,000 wallpapers takes at most 48 ms per key press.
- The preview under the pointer appears after 0.33 s, including the 0.25 s that the pointer has to rest.

**Memory (Ran):** 19 MB when started at login without a window, 57 MB with the window open, at most 114 MB after scrolling through everything, 74 to 91 MB after closing the window. SwiftUI keeps closed windows. Removing the content on closing did not help: parts of the old window stayed behind each time.

**Files (Ran):**
- A copy of a locked file is locked as well and can't be deleted. A copy of a link is only a link. `ImportedWallpaper.adding` handles both.
- `FileManager`'s `.itemReplacementDirectory` is on the same disk as the library, so moving a finished copy into place takes no time.
- With a damaged database, `ModelContainer` throws and leaves the file as it is.

**macOS and SwiftUI (Ran):**
- `Window` with `.defaultLaunchBehavior(.suppressed)` can be opened from `applicationDidFinishLaunching`. That way the app can start without a window at login.
- macOS doesn't update the menus of an app in the background. Shortcuts then act on old menu items. In the active app they work even if the menu was never opened.
- macOS doesn't let a background app activate itself. A SwiftUI alert did activate it, a confirmation dialog didn't.
- `SMAppService` was only read, never changed, on the owner's Mac. Whether macOS marks the start as a login start (`keyAELaunchedAsLogInItem`) is unverified.

**Driving the app from inside (for tests):**
- `mouseEntered` and `mouseMoved` called on every `NSHostingView` of a window trigger `onHover`, without moving the real pointer.
- A key press has to be made from a `CGEvent`. With a hand-made `NSEvent`, shortcuts with ⇧ are not recognized.
- `SCStreamConfiguration.includeChildWindows` includes sheets in a picture of a window. On a locked Mac nothing can be recorded; `cacheDisplay(in:to:)` still draws a window without its translucent parts.

## Playlists (Phase 4)

**In the running app (Ran):**
- A playlist with a one-minute interval changed every 60.01 seconds, also while windows covered the desktop.
- With set times one minute apart it changed on the full minute, three times within 5 ms.
- Frozen for 130 seconds, which is two missed changes, the app changed once within a second after it continued. Real sleep was not tested.
- 59 changes in one minute, with a clock 1,200 times faster and real videos: memory stayed between 53 and 57 MB, and one player was left at the end. A change with its crossfade costs 129 ms of CPU time.
- A library of the Phase 3 version opened with its wallpaper, favorite and mood, and gained the table for playlists.

**Crossfade (Ran):** a screen recording showed nothing but mixes of both pictures, never darker and never going back. At most two wallpapers are visible while a third one loads. With `animator()`, the opacity of a view without a layer of its own rises step by step; with one, macOS draws the fade.

**Clock and calendar:**
- `Calendar.date(bySettingHour:minute:second:of:matchingPolicy:)` with `.nextTime` should give the next time that exists. Where the clock changes by half an hour (Lord Howe Island), it gave the next day (Ran, macOS 27.3.1). `TimeZone.firstMoment(showing:)` computes it without a calendar.
- `NSTimeZone.systemTimeZone` keeps its first value (Header). `TimeZone.autoupdatingCurrent` follows changes. macOS reports them with `NSSystemTimeZoneDidChange`, and changes of the clock with `NSSystemClockDidChange` (Header). In tests both notifications were only simulated.
- `Task.sleep` with the clock `.continuous` keeps counting while the Mac sleeps (Header).

**Interface (Ran):**
- The first click into an inactive window only activates it. Clicks on tiles do not get through, clicks on toolbar buttons do.
- "Add to Playlist" in the context menu of every tile, with its own `@Query`, did not make scrolling measurably slower.

**Driving the app from inside (for tests), in addition to Phase 3:**
- With `isKeyWindow` and `NSApplication.isActive` replaced by "yes" in the test copy, `sendEvent` delivers clicks without taking the keyboard from the owner. A window with `alphaValue` 0.004 and `ignoresMouseEvents` stays out of the way.
- Dragging a row in a `List` can be simulated with the data source of its `NSOutlineView`, if `draggingSession(willBeginAt:)` is called first.
- `defaults write` takes a value that starts with `{` only after `-string`.

## Creator and export (Phase 5)

Measured on the M5 on battery. The export uses `AVAssetReader` and `AVAssetWriter` instead of `AVAssetExportSession`, to control quality, the exact frames and the encoder.

**Encoder settings (Ran)**, with a real 4K clip of 10 seconds, 30 frames per second and 33.7 MB. The hardware encoder was required each time:

| Quality | Mbit/s | Closeness to the original | Frames per second |
|---|---|---|---|
| nothing chosen | 24.6 | 50.8 dB | 68 |
| 0.5 | 3.1 | 38.9 dB | 73 |
| 0.6 | 6.6 | 42.4 dB | 72 |
| 0.7 | 12.7 | 46.1 dB | 72 |
| **0.75 (now)** | 15.7 | 47.5 dB | 69 |
| 0.8 | 21.3 | 49.5 dB | 45 |

- Above about 40 dB a difference is hard to see. Six other clips came out with 45 to 63 dB at 0.2 to 5.8 Mbit/s. Dark areas, where stripes would show first, had at least 42 dB.
- A fixed data rate gave the same quality as a quality setting with that rate, but it doesn't adapt to the picture.

**Speed and memory (Ran):**
- One minute of 4K, cropped and with a crossfade: 22 s, 5.3 s of CPU time, memory steady at 288 MB. Ten seconds of 4K take 3.9 s in the app, including adding it to the library.
- The preview of a 4K clip plays about 0.6 s after opening it. The shortest loop with a crossfade, 0.55 s long, plays without late frames.
- "Find Loop Point" takes up to 0.25 s with 4K. In a clip that repeats after five seconds, it found the exact frame from four different starting points.
- Leaving the page frees the player. After 188 random steps with six videos, every closed video was freed.

**Frames (Ran):**
- A composition picks its frames by time. If a moment lies exactly between two frames, rounding decides which one appears. Reading 0.375 frames late avoids that for all speeds from 0.25× to 4×; half a frame does not at 1.5×.
- `AVAssetImageGenerator.images(for:)` once gave a picture 0.2 s away from the requested time, although only 0.13 s were allowed.
- `AVAssetImageGenerator.image(at:)` can't be used with a generator that the main actor keeps. The version with a callback can.

**HDR (Ran):** artificial clips in both HDR formats become normal ones (BT.709). Medium tones come out a little brighter than when macOS shows the same clip on a normal display, by up to 10 of 255 steps for HLG (iPhone) and 20 for PQ. A real iPhone video was not tested.

**A full disk (Ran):** exporting to a disk image of 12 MB gives `AVError.diskFull`. The app says so in its own words and leaves no file behind.

**SwiftUI (Ran):**
- The entries of a `Picker` can stay in memory after their page is gone. If the closure of the `ForEach` uses `self`, everything the selection belongs to stays as well. `CreatorPageTests` watches over this. While another app is active and the pointer rests on the page, as after dropping a video from Finder, the menus also keep the binding of their selection, and with it the editor. `EditPreview.stop()` therefore frees the player and all pictures itself, and a few kilobytes remain.
- Every change of `VideoEditor.edit` updates the whole form, which takes 4 to 5 ms. The crop frame therefore keeps its movement in `@GestureState` until the end. A shape with a hole has to be drawn again each time, plain rectangles are only moved. Together this lowered the late frames from 8 to 23% to under 2%.
- In a `NavigationStack` inside of a `NavigationSplitView`, SwiftUI makes the page twice when a window gets its content: the first one appears, the second one appears, and then the first one disappears, all in the same turn of the run loop. Each has its own `@State`. So `onDisappear` must not simply stop what both share, see `EditPreview.disappear`. `WallpaperPreview` and `RemotePreview` are not affected, because each page gets players of its own. Closing the app's window and opening it again makes no new page (macOS 27.3.1): SwiftUI keeps the old one with its `@State`. Checked on 2026-12-28 with log lines in a trial copy of the app, and with a small program that tried eleven arrangements. It also happens in a window that is never shown, so a test can watch over it: `CreatorInMainWindowTests`.

**Driving the app from inside (for tests), in addition to Phases 3 and 4:**
- A window with only two points at the edge of the screen counts as visible and plays its videos, and ScreenCaptureKit photographs all of it.
- macOS moves a window with a title bar back onto the screen when it first appears. Overriding `constrainFrameRect(_:to:)` prevents that (Ran). The pictures in the README are taken this way: the real interface with a pretend library, photographed through `SCShareableContent.currentProcess`.
- A window whose `backingScaleFactor` is overridden with 4, with a view in it that has `.scaleEffect(2)`, is photographed at four times its size and stays sharp (Ran). `cacheDisplay` into a larger bitmap and `scaleEffect` alone only enlarge finished pixels.
- Now and then ScreenCaptureKit refuses to take a picture (error -3811) and does it a moment later (Ran). `interface.swift` tries again.
- A headless Chrome only paints the page in front. Others wait forever for `requestAnimationFrame` and screenshots. And a `canvas` can turn black while many large ones are drawn, so `landscape.js` checks each one (Ran).
- An Objective-C exception inside a Swift task, for example from calling a method that a view doesn't have, is caught by AppKit. The task never continues, and the app crashes later in an unrelated `assumeIsolated`. The system log has the exception: search for `NSInvalidArgumentException`.

## Animated and interactive scenes (Phase 6)

**Shaders without Xcode's compiler (Ran):** Xcode 27.3 comes without the Metal compiler. `xcodebuild -showComponent MetalToolchain` says "uninstalled", and `.metal` files fail to build until it is downloaded. `makeLibrary(source:)` needs nothing. The first use of a scene takes 60 to 100 ms, away from the main thread. Afterwards macOS has the result in its cache, and it takes a few milliseconds.

**The display link, `CAMetalDisplayLink` (Ran):**
- It keeps 60, 30, 20 and 15 frames per second exactly, and stops while its window is not on screen.
- Asking its layer for `nextDrawable()` throws an Objective-C exception.
- Frames drawn before the window is visible are lost, and their `presentedTime` is 0. The window stayed black for about 100 ms, also with `presentsWithTransaction`. A still picture in an ordinary layer on top solves it.
- That picture must be an `IOSurface`. A `CGImage` with ten bits per color was converted on the main thread, which blocked it for 60 ms. With a surface, a change of the wallpaper never blocks it for more than 6 ms.

**Cost (Ran):** optimized build, a nearly transparent window over the whole display, on battery. Other apps kept the screen busy during the measurement, so WindowServer's share can't be seen, and the figures are differences to the same state without a wallpaper.

| Wallpaper | Frames per second | Graphics chip | CPU of the app |
|---|---|---|---|
| 4K video | 30 | +140 to 155 mW | 2.2%, and 2.4% in its decoder |
| 4K video, reduced | 15 | +100 to 110 mW | 2.2%, and 2.4% in its decoder |
| Color Drift | 30 | +110 to 120 mW | 2.4% |
| | 15 | +55 to 70 mW | 1.2% |
| Fireflies | 30 | +145 to 160 mW | 2.6% |
| | 20 | +115 mW | 1.8% |
| Night Rain | 60 | +225 to 240 mW | 4.3 to 5.1% |
| | 30 | +130 to 145 mW | 2.6% |

- Covered by windows, the real app used 0.01 s of CPU time in 6 s.
- One frame keeps the graphics chip busy for 0.3 to 1.2 ms on this display, and for up to 5 ms at 3008 × 1692 points.
- Memory: 74 to 97 MB with a scene, 28 MB with a video. About 40 MB belong to the graphics driver and stay once a scene was shown. 120 changes between scenes and a video showed no growth.
- A scene holds no lock that keeps the Mac from sleeping.

**Pointer (Ran):** `NSEvent.mouseLocation` followed the owner's pointer in a program for which `AXIsProcessTrusted()` was false. Reading the position needs no permission. The header says only key-related global monitors need one (Header).

**Time:** the graphics chip computes with 32-bit numbers. After days, a growing time would have too few decimal places left, and movements would jerk. So every movement repeats after 900 seconds, and a test compares the pictures on both sides of the seam.

## Lock Screen (Phase 7)

How it works, what was checked and why this route was chosen is in [LOCK-SCREEN.md](LOCK-SCREEN.md). These are the facts behind it, checked on 2026-12-25.

**On this Mac, macOS 27.3.1 (Ran, read-only)**

- `WallpaperAgent` has version 313.2.6. Eleven extensions are registered for `com.apple.wallpaper`, all from Apple (`pluginkit -m -v -p com.apple.wallpaper`).
- `/System/Library/ExtensionKit/ExtensionPoints/com.apple.wallpaper.appexpt` requires the permission `com.apple.private.wallpaper.extension`. Apple's own `WallpaperAerialsExtension` runs without it.
- `WallpaperExtensionKit` loads, and all 15 classes that Phosphene names exist. `WallpaperRemoteContextXPC` has its field `box` and `WallpaperSnapshotXPC` its field `rawValue` at offset 8, as Phosphene and Aerial expect.
- `WallpaperExtensionXPCProtocol` has 22 required methods. Phosphene and Aerial implement 21. The missing one is `restoreSelectedChoicesFor:reply:`. Like `selectedChoicesDidChangeFor:reply:`, it hands over a `WallpaperChoiceIDsXPC` and wants an error or nil back.
- The SDKs contain lists of the symbols in private frameworks (`System/Library/PrivateFrameworks/*.framework/*.tbd`). The Command Line Tools still have the SDKs for 15.4 and 26.4, so comparing them shows what changed: `restoreSelectedChoices` is new since 26.4.
- The chosen wallpapers are in `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`. Each entry has a `Desktop` and an `Idle` part (the screen saver), and each part names a provider. An entry can name an extension that is no longer installed. macOS then shows its default picture.
- macOS rewrites that file by itself whenever the display wakes or the Mac is unlocked. So a backup has to compare the contents, not the date.
- `WallpaperAgent` logs each lock: `/usr/bin/log show --last 5m --predicate 'process == "WallpaperAgent" AND eventMessage CONTAINS "Presentation mode did change"'` shows `'locked' -> 'default'` when the Mac is unlocked. Useful for counting lock cycles.
- `aerials/manifest/entries.json` has version 1, 156 videos, 5 categories and 63 subcategories. 44 videos have an optional field `group`, which no project writes. The installed video is HEVC, 3840×2160, 240 frames per second, 12.4 Mbit/s.
- The aerials extension names the hidden settings `AerialManifestLocalPathOverride`, `AerialManifestForceLocal` and `AerialManifestURLOverride`. They belong to `com.apple.wallpaper.aerial`.
- macOS describes its interface itself. `NSXPCInterface(with: objc_getProtocol("WallpaperExtensionKit.WallpaperExtensionXPCProtocol"))` needs no copied header and allows the right classes by itself. `_protocol_getMethodTypeEncoding` shows the full signatures. A reply with other types is refused ("incompatible reply block signature").
- Apple's private objects can be made without writing into memory: archive a description with `NSKeyedArchiver` and read it back as Apple's class. The entry is the name of the Swift type inside, for example `UInt32` for `WallpaperRemoteContextXPC`, `WallpaperSettingsViewModels`, `WallpaperID` or `WallpaperUpdateRequest`. See `PrivateObject.swift`.
- A request for a wallpaper (`WallpaperCreationRequestXPC`) contains `configuration`, `destination` (`size`, `scaleFactor`, `directDisplayID`, `colorSpace`), `isPreview`, `presentationMode`, `activityState`, `systemAppearance` and `debugBackgrounds`. Updates contain a `destination` too, so the size can change.
- An ad hoc signature is enough. `WallpaperAgent` adds a new extension to its list as soon as the app is built, and starts it about 62 seconds later to ask for its tile. No restart and no account are needed. Follow it with `/usr/bin/log show --last 5m --info --predicate 'process == "WallpaperAgent" AND (category == "catalog" OR category == "extension-proxy")'`.
- `NSXPCConnection.setCodeSigningRequirement` crashes on the connection that an extension gets (a null pointer in `xpc_connection_set_peer_code_signing_requirement`). An `NSXPCListener` in a test doesn't show that, so always try a new version with the real agent too.
- An extension can't be started from the Terminal ("An XPC Service cannot be run directly"). Test its code with a stand-in that connects through `NSXPCListener.anonymous()`. The asking side has to be Objective-C, because Swift can't name Apple's private types in a reply.
- The private window functions behind SkyLightWindow exist: `SLSSpaceCreate`, `SLSSpaceSetAbsoluteLevel`, `SLSShowSpaces` and `SLSSpaceAddWindowsAndRemoveFromSpaces`. None was called.

**The test extension on the Lock Screen, macOS 27.3.1 (Ran, 2026-12-25)**

- The color was visible on the Lock Screen (seen by the owner), with an ad hoc signature.
- On a lock, the `update` with mode `locked` came within 2 ms, and the notification `com.apple.screenIsLocked` 8 to 19 ms later. So use the `update`.
- The extension keeps running while the Mac is locked: a timer fired every second during a lock of 6.9 seconds.
- When the display goes dark, all surfaces get the activity `suspended`, and `active` when it comes back. That is the moment to stop and start a video.
- An extension that isn't chosen is frozen by macOS. Notifications then arrive late and all at once. After about five minutes `WallpaperAgent` closes the connection.
- When a tile is chosen, macOS asks `isChoiceDownloaded`, then for one surface for the desktop and one for the preview in System Settings, and for three still pictures.
- After choosing it, the list of wallpapers had only two entries left, `AllSpacesAndDisplays` and `SystemDefault`. The `Idle` part (screen saver) keeps its old choice.
- `NSWorkspace.setDesktopImageURL` with `/System/Library/CoreServices/DefaultDesktop.heic` replaced the extension in all `Desktop` parts and needs no permission.
- `lsregister -u` on the app removes the extension from the list and ends it at once. A program can't delete its folder in `~/Library/Containers` completely ("Operation not permitted").
- The Claude app has neither Accessibility nor Screen Recording permission, so it can't click in System Settings. `open "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension"` opens the right page.

**The real extension, macOS 27.3.1 (Ran, 2026-12-25)**

With macOS's own agent and a trial copy of the app:

- The extension reads the shared folder from inside its sandbox. The same code in a program with exactly these permissions also played the video, and was refused outside of the folder (error 257).
- The first start of the app after a build registers it again. That ended the running extension with SIGTERM ("interruptionHandler called" in the agent's log), and the agent started it again about a minute later. A second start of the app left it alone.
- The agent remembers the place from which it first started an extension. A copy with the same identifier in another place is not started any more ("Attempt to re-bootstrap service from different path, will use existing" in the log), and the request ends without an answer. That lasts until `WallpaperAgent` restarts. A new identifier works at once, so use a fresh one when a trial copy stays silent.
- The agent asks for the tile again about a minute after an app is registered. In the owner's test it also asked 22 seconds before the tile was chosen, probably because the wallpaper page was opened. Registering the extension doesn't change `Index.plist`.

Playing a video on an `AVSampleBufferDisplayLayer`, recorded in the tests:

- Compressed frames from `AVAssetReaderTrackOutput` can be handed over as they are, with new times for each repetition. Two readers in turn, the second one opened ahead, give a loop without a gap.
- An `AVAssetReaderOutput` doesn't keep its reader alive. Without a reference to the reader, it ends silently.
- In a trimmed video each frame has two times. `outputPresentationTimeStamp` is the one after trimming. Frames from before the start are included, marked with `doNotDisplay`, because the others need them.
- `isReadyForMoreMediaData` stays true for more than a second of video. A change of quality is only seen after that, so the player hands over one second at most.
- `hasSufficientMediaDataForReliablePlaybackStart` stays false while the clock stands still, so it can't be used to wait for the start. A pause of 80 ms before starting the clock was enough: no frame was missing.
- The layer decodes a frame at the decoding time that the frame names, not as early as possible. With reordered frames, the times in the file can be two frames later than the time for showing. On a busy Mac the player then skipped 10 to 15 of 90 frames, while the desktop's `AVPlayer` skipped none. Naming a time half a second earlier solved it: 0 skipped at a load of 8. It takes no more memory (64 MB, and 157 MB in the decoder, for a real 4K video).
- After a failure, the layer works again only after `flush` (Header). The player then opens the video again, at most three times per lock.
- A sample with `displayImmediately` shows a still picture whatever the clock says. So one layer is enough for both, and nothing has to be added later.
- Cost with a 4K video at 30 frames per second: 45 MB and 2.3% of one processor core, without the decoder. With only the still picture 42 MB and 0.03%. For the first two seconds it takes 86 MB, while the picture is read.
- A recording of an app's own window leaves out what another program draws in it: that part stays grey. Only drawing from the same program can be recorded. So a test can't show what the real extension draws in a window.

**From Apple's documentation**

- Since macOS 27.0, access to the app folders of another developer team is denied without a question to the user ([release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes)). So app and extension should not exchange files through the extension's own folder.
- The sandbox can be opened for one folder in the home folder with `com.apple.security.temporary-exception.files.home-relative-path.read-only` ([reference](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html)). Sandbox settings need no approval by Apple ([TN3125](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles)).

**From other projects (Source)**

- A plain layer with a picture stayed black in Phosphene's tests, and so did a video layer that was added later. Ours has its one video layer from the start.
- A stuck `WallpaperAgent` connects again and again without asking anything. Phosphene then restarts it by itself. KineticWall leaves that to a button.
- `AVPlayerLayer` shows nothing inside the extension and reports no error. Both projects feed an `AVSampleBufferDisplayLayer` themselves, so the video renderer from Phase 1 can't be reused there. `PlaybackPolicy` can.
- The extension learns of a lock through `presentationMode` in `update` requests and through the notification `com.apple.screenIsLocked`. Phosphene says the notification comes first. On 27.3.1 it was the other way round, see above.
- Both projects change `encodeWithCoder:` of `WallpaperSnapshotXPC`, because otherwise the still pictures stayed empty and the Lock Screen was grey for a moment. On 27.3.1 a still picture arrived without that change (Ran, but not yet with the real agent).
- An unsigned extension does not start, and the request ends after 32 seconds.
- `WallpaperAgent` can start any registered copy of the extension, even a deleted one. Keep a single copy and unregister old builds.
- When the app is replaced, macOS ends the running extension, but `WallpaperAgent` keeps the dead connection. The desktop stays grey until it is restarted.
- When a display is switched off, macOS can replace it with an invisible one that takes no pictures. Handing over more fills the memory (Aerial #205).
- The code of `phonto`, another live wallpaper for the Mac, is under GPL-3.0. Don't copy from it. Phosphene, Aerial, PaperSaver, Loomwall and LivePaper are MIT.

## Release and accessibility (Phase 9)

**Keyboard and VoiceOver (Ran):**

- While a key is held down, SwiftUI keeps calling the `onKeyPress` handler of the first press, with the values from that moment. What changes in between has to live in an object. See `Place` in `SelectableGrid`.
- A page with a text field gives it the keyboard focus when it opens, with all text selected. The next key overwrites it. `defaultFocus` on something harmless prevents that.
- `scrollTo` follows the selection through 1,000 tiles. Holding the down arrow costs 11 ms per press on mains power and 16 ms on battery. The selection has to be state of the grid itself: in the page around it, each press took 5 ms more.
- An app can read its own accessibility tree without a permission, with `AXUIElementCreateApplication(getpid())`. The question has to come from the main thread. SwiftUI fills the tree only after the first question.
- `.accessibilityElement()` hides a context menu that comes before it. Put `.contextMenu` last.
- Scrolling with the new tiles: 0 to 0.3% late frames, as before.

**Reduce Motion:** `NSWorkspace.accessibilityDisplayShouldReduceMotion` and `accessibilityDisplayOptionsDidChangeNotification` (Header). The setting itself was never changed on the owner's Mac, only simulated.

**App icon (Ran):** an Icon Composer document is a folder with `icon.json` and SVG files. `ictool` inside Icon Composer renders it to pictures, in all appearances: `ictool AppIcon.icon --export-image --output-file icon.png --platform macOS --rendition Default --width 128 --height 128 --scale 2`.

**Building for daily use (Ran):**

- macOS adds data to files on the Desktop, and `codesign --verify --strict` then refuses the app ("resource fork, Finder information, or similar detritus not allowed"). So build in a temporary folder.
- In a terminal with UTF-8, `/bin/sh` takes a curly quotation mark right behind `$name` as a part of the name ("unbound variable"). Write `${name}`, and try scripts with `LC_ALL=en_US.UTF-8`. With the character set `C` the error doesn't show.
- `lsregister -f` alone does not register the extension inside the app. It needs `-trusted` as well. Opening the app does it too.
- A release build has no `-libraryFolder`. `open -n --env CFFIXED_USER_HOME=<folder> <app>` gives it a home folder of its own.

## Network and connectors (version 1.0)

Checked on 2026-12-26 unless stated otherwise.

**What macOS does with requests (Ran, against a server on the same Mac):**

- When a server redirects a request, `URLSession` removes the header `Authorization`, even if the new address is on the same server. Any other header, such as `X-Api-Key`, goes along, **also to a different server**. `Web.redirect` therefore decides that itself.
- Without any setting in `Info.plist`, macOS 27.3 allows `http://` for private IP addresses, `localhost`, names ending in `.local` and names without a dot. Everywhere else it blocks it before asking (`URLError.appTransportSecurityRequiresSecureConnection`). `NSAllowsLocalNetworking` changed nothing. macOS 26 was not checked.
- An interrupted download leaves `downloadTaskResumeData`, if the server names an `ETag` and accepts ranges. The next request then asks only for the rest.
- `task.observe(\.countOfBytesReceived)` in `urlSession(_:didCreateTask:)` reports the progress of the async functions as well.

**Keychain (Ran):**

- The data protection keychain refuses an app that is only signed for this Mac (`-34018`). The login keychain works.
- To the keychain, each build signed that way is a different app. Reading an entry of the version before needs the user's password. Without a dialog it fails with `-25293`. Changing the entry works.

**S3 (Source: Amazon's user guide, "Authenticating requests"):**

- The four published examples lead to the same signatures in `S3Signature`. An imitation of S3 in another language, which calculates each signature from the raw request, accepted all requests of the app, also for names such as `Größe & Tiefe+1.mov` and `folder one/日本.mov`.
- Every page of the user guide is also there as text: replace `.html` with `.md`.
- Amazon itself (Ran, without a key, with the public bucket `noaa-goes16`): the app lists it page by page. In another region it answers with `301`, `PermanentRedirect` and the right region in the header `x-amz-bucket-region`. A missing bucket is `404`, `NoSuchBucket`. The example key from the documentation is refused with `InvalidAccessKeyId`.

**NASA (Ran, and Source: images.nasa.gov/docs):**

- `https://images-api.nasa.gov` needs no key. `/search?q=…&media_type=video` finds videos, and `/asset/<id>` lists the files of one.
- The files end in `~orig`, `~large`, `~medium`, `~small`, `~preview` and `~mobile`, and not every video has all of them. The sizes are only in the answer to `HEAD`. One example: 439, 71 and 46 MB for the original, medium and small.
- Addresses come with `http://` and can contain spaces.
- Most videos have a creator called NASA and are free of copyright. NASA wants to be named, not to appear as a supporter, and its logo not to be used.

**Terms of services (Source, read on 2026-12-26):**

- **Pixabay** ([documentation](https://pixabay.com/api/docs/)) wants people to see where results come from, answers to be kept for 24 hours, and no mass downloads. At most 100 requests per minute and key. Nothing forbids a wallpaper app, as long as it doesn't bring the videos along.
- **Pexels** ([guidelines](https://www.pexels.com/api/documentation/)) forbids making its content available as a wallpaper app. So there is no connector for it.

**Without a connector,** the app makes no request: only `Web` uses `URLSession`, and only connectors use `Web`. The two exceptions are the preview of a video that isn't downloaded yet and its first picture, which `AVFoundation` loads, also only inside a connector. The extension for the Lock Screen has no permission for the network at all.

**Previews without sound (Ran):** a preview that was only muted kept the Mac awake in 4 of 4 checks, one second apart. With the sound track of its `AVPlayerItem` switched off, the lock was gone after the first second, and the video went on. The tracks are known when the status is `readyToPlay`. Waiting for that status with `publisher(for:).values` missed it.

**Scrolling through results (Ran, optimized build, 120 results with pictures, 1,400 points per second):** like the library's grid with 1,000 wallpapers in the same run. A full-screen video was playing at the same time, so both had about 13% late frames instead of the usual less than 1%. Without preparing the next pictures it was 20%. Each picture is requested once: 640 pixels take 1 MB when they are ready to be drawn and about 40 KB as a JPEG, so all of them stay in memory as JPEGs.

**Window layout (Ran):**

- On the Mac, a page that opens in a `NavigationStack` replaces everything in its column, also what lies around the stack. A bar for all pages has to be part of each one.
- To find the smallest size of a window, macOS offers its content a width of zero. A text with `.fixedSize(horizontal: false, vertical: true)` then becomes hundreds of points high, and the whole window content grows beyond the window. Use `lineLimit` outside of scroll views.

## Disk image (version 1.0)

- Every build and every archive registers its copy of the app with macOS (`builtin-lsregisterurl` in the log of the build). So `make-dmg.sh` unregisters it again.
- Since macOS 27, `hdiutil` is deprecated in favor of `diskutil image` (Header: `man hdiutil`). It still works. `make-dmg.sh` already ejects with `diskutil eject`. It still creates and converts with `hdiutil`, because `diskutil image create blank` offers no HFS+. With APFS, the window in Finder would have to be checked again.
- **A release build measures test coverage unless it is told not to (Xcode 27.3, Ran).** The project has no stored scheme, and the one that Xcode makes up sets `CLANG_COVERAGE_MAPPING = YES` for every build. Each function of the finished app then had a counter, and the extension left a `default.profraw` in its container. `ENABLE_CODE_COVERAGE = NO` for Release in the project turns this off.
- **A program contains the folders of its source files (Ran),** and with them the name of the user who built it: in the entries for debuggers, and in the names of the coverage counters. `strings -a` doesn't show them, because it skips the table of symbols. `grep -a` does. `make-dmg.sh` removes the entries for debuggers, keeps the names of functions for crash reports, and refuses to finish if the home folder is still in the DMG. Without both, the app shrank from 12.2 to 8.9 MB. The same setting (`DEPLOYMENT_POSTPROCESSING`) also leaves out the permission `get-task-allow`, with which other programs may look into the running app.
- The bookmark of the window's background contains the folder in which the DMG was made. `make-dmg.sh` works in `/tmp`, because the usual temporary folder belongs to a single user.
- `.DS_Store` holds the arrangement of a Finder window: a small file system with one tree of entries. `dmg-window.swift` writes it. Finder's own files have the same structure (Ran: one reader for both). The background is a bookmark in the entry `pBBk`.
- Finder opened the window in the size and at the place from the file (Ran, by asking macOS for the frame of the window). The picture behind the icons was not checked that way.
- **Replacing the app in Applications (log of 2026-12-26):** macOS noticed the exchange at once. A minute later it started the new Lock Screen extension, but only for the tile in System Settings. It asked the new one for the wallpaper itself only when the wallpaper service was restarted, five minutes after the exchange. The next lock then reached the new extension. Whether a lock without the restart would have been enough is not known.
- **The same with the app's own question (log of 2026-12-26, build 3 to 4):** after "Refresh", the wallpaper service started again, and the new extension was connected 0.2 seconds later. A lock ten seconds after that reached it. The log can't tell what the Lock Screen looked like. Build 5, without coverage and without `get-task-allow`, was taken over in the same way.
- An app on the finished image is on a volume that `URLResourceValues.volumeIsReadOnly` reports as read-only. macOS's own part of the disk is not reported that way.
- `spctl -a -t exec` rejects the app, as expected without a developer account. On a Mac that downloaded it, the user has to allow it once in System Settings > Privacy & Security.

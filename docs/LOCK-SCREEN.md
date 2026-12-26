# Lock Screen

An experiment, off by default. This document explains how it works, what was checked, what to do when something is wrong, and why it was built this way. **Ran**, **Header** and **Source** mean the same as in [FINDINGS.md](FINDINGS.md). Everything was checked on macOS 27.3.1 (26C91).

## State

- On 2026-12-25 the owner saw a color of our own test extension on the Lock Screen. That proved the route.
- Since then the real extension exists. macOS starts it, and it plays the video in every test that is possible without locking the Mac.
- The owner uses it since 2026-12-25. The log shows how the extension got every lock within 4 milliseconds, and a lock of two minutes with a dark display in between, without an error.

Apple has published nothing about this, so any update of macOS can break it. The Lock Screen would then show another picture until the app is adapted. The wallpaper on the desktop does not use this route and would keep working.

## How it works

A system process called `WallpaperAgent` shows the system wallpaper on the desktop and on the Lock Screen. It does not draw by itself. It asks an extension, a small program inside an app. Apple has one for photos, one for aerial videos and so on. KineticWall brings one of its own, and the user chooses it in System Settings like any other wallpaper. There is one choice for both places.

On the desktop, KineticWall's normal window covers it as before.

| Step | Who | What happens |
|---|---|---|
| 1 | User | Chooses "Current Wallpaper" under "KineticWall" in System Settings > Wallpaper. `LockScreenGuide` leads there the first time that someone wants a wallpaper on the Lock Screen, but it also works without it |
| 2 | App | Notices the choice and turns the feature on. Copies the video and its first frame into the shared folder, writes the list `content.json`, and sends a signal |
| 3 | App | Until then, it notes the current system wallpaper with every change, for "Restore Original" |
| 4 | macOS | Starts the extension, also when the app is closed, and asks for a surface for each place |
| 5 | Extension | Shows the first frame as a still picture. Nothing is decoded |
| 6 | macOS | Says that the Mac was locked. The extension opens the video and plays it in a loop |
| 7 | macOS | Says that the Mac was unlocked. The video stops. Five seconds later the still picture is back and the video closed |

**The rules for playing** are in `PlaybackPolicy.lockScreenPlayback`. The video plays only while the Mac is locked and the display is on. It follows the pause in the menu, the battery setting and "Reduce motion". After 30 minutes without a break it rests until the display goes dark or the Mac is unlocked. The preview in System Settings never plays.

**Which wallpaper:** the same as on the desktop, or one of its own. `Desktop` keeps that choice and hands the right files to `LockScreen`. The extension doesn't know the difference. On the desktop, it then shows the wallpaper of the Lock Screen as well, but only below the app's own window.

**After an update of the app,** macOS may go on using the extension of the version before. `LockScreen` remembers the build for which it was set up, and the main window asks once whether it may restart the wallpaper service.

**Scenes** appear as a still picture.

**Several displays** each get their own wallpaper, as on the desktop. This was only tested with pretend displays.

### The parts

| Where | What |
|---|---|
| `KineticWall/LockScreen/LockScreenProvider.swift` | The protocol. Everything undocumented is behind it |
| `KineticWall/LockScreen/LockScreen.swift` | What the settings show: off, waiting for the user's choice, or active |
| `KineticWall/LockScreen/WallpaperExtension.swift` | The provider for this route |
| `KineticWall/LockScreen/LockScreenPreparation.swift` | Fills the shared folder |
| `KineticWall/LockScreen/SystemWallpaper.swift` | Notes the earlier wallpaper and brings it back |
| `KineticWall/LockScreen/FolderWatcher.swift` | Notices when macOS replaces its list of wallpapers. The app only reads that list |
| `LockScreenExtension/` | The extension. All files except `LockScreenExtension.swift` also belong to the app, which uses them to check the interface, and to the tests |
| `~/Library/Application Support/KineticWall/LockScreen` | The shared folder. It is the only folder of the user that the extension may read, and it may not write there |

The path of the folder is the build setting `LOCK_SCREEN_FOLDER`. It ends up in the permissions of the extension and in its `Info.plist`.

### Why the extension plays the video itself

`AVPlayer` shows nothing there and reports no error (Source). So `LoopingVideo` reads the compressed frames from the file, and `LockScreenPlayer` hands them to an `AVSampleBufferDisplayLayer`, which decodes and shows them. It never hands over more than a second in advance and never more than the layer asks for. Each frame is decoded half a second before it is due. Without that reserve, a busy Mac skipped one frame in nine.

### Safety

- Before the feature can be turned on, the app checks the version of macOS (26 or 27), every class, all 22 questions and the position of the fields it writes to. The extension does the same before it answers macOS. If anything differs, it stays off and says so.
- The list of questions comes from macOS itself instead of a copy.
- No file of macOS is changed.
- `WallpaperAgent` is only restarted by a button in the settings that asks first.

### Restore Original

- If macOS showed a still picture before, the button brings it back by itself, with the public function `NSWorkspace.setDesktopImageURL`.
- That function can't choose Apple's moving wallpapers. The app then opens the right page of System Settings and says what to do.
- Afterwards the shared folder is deleted. There is no system file to repair.
- As long as macOS still shows ours after that, the app doesn't turn itself on again. It does when the tile is chosen anew.

## When something is wrong

- **The Lock Screen is grey, or shows an old wallpaper after an update of the app.** Use "Restart Wallpaper Service" in the menu next to the Lock Screen under "My Screens", or in the settings. In the Terminal, `killall WallpaperAgent` does the same. macOS starts it again at once. Both open-source projects need this too (Source).
- **"KineticWall" is missing in System Settings.** After a new build it takes about a minute. If the app was moved, for example from Xcode's folder to Applications, macOS keeps looking for the extension in the old place until its wallpaper service restarts. The same button helps. The tile is always there. Until the app has prepared a wallpaper, it shows a calm blue picture.
- **Look at the log:** `/usr/bin/log show --last 10m --info --predicate 'category == "lockscreen"'`. "Prepared by the app: 1" means that the extension could read one wallpaper.
- **Never build a second copy with the same identifier while the feature is in use.** macOS may start the wrong one, even after it was deleted. [CLAUDE.md](../CLAUDE.md) has the commands for test builds.

## What was checked

**With macOS itself (Ran, 2026-12-25).** A trial copy with an identifier of its own:

- macOS started the extension 63 seconds after the build, connected and accepted the tile.
- The extension could read the shared folder from inside its sandbox, and heard the app's signal at once.
- The first start of the app after a build ended the running extension, and macOS started it again about a minute later. Later starts of the app left it alone.
- macOS's list of chosen wallpapers stayed the same.

**With a stand-in for `WallpaperAgent` (Ran).** The tests ask the extension's real code with Apple's own request objects and record what appears in a window:

- All 22 questions are answered.
- The video plays while "locked", starts over without a gap, and stops after unlocking.
- A dark display, the battery setting, a pause, a new wallpaper, a damaged video, a missing wallpaper and the 30 minutes.

**With the permissions of the extension (Ran).** The same code in a program with the extension's sandbox played a 4K video. Outside of its folder it was refused.

**Endurance (Ran).** 160 loops in 40 seconds, and 68 locks in 32 seconds: memory stayed at 44 MB, and no file stayed open. A real 4K video with 30 frames per second takes 64 MB and 1.9% of one processor core, plus 157 MB and 1.8% in the system's decoder. At rest it is 0.03%.

**The color test by the owner (2026-12-25, 14:07).** Three locks, for 1.7, 0.9 and 6.9 seconds. The Lock Screen was orange, as intended. macOS told the extension about each lock within two milliseconds and let it run while the Mac was locked.

**Not verified**

- The video on the real Lock Screen, ten locks in a row, a restart of the Mac, and Restore Original on the real desktop.
- "Restart Wallpaper Service…". Trying it restarts a part of macOS, so it was only tested with a pretend one.
- macOS 26, a second display, several Spaces, and how long macOS lets the extension run during a long lock.
- What the login window shows after a restart. No project claims to change the picture before the first login.

## Why this route

The owner chose route A on 2026-12-25. Route B is the fallback.

### The two routes compared

| | A. Wallpaper extension | B. Aerials catalog |
|---|---|---|
| How it works | Our own extension draws the video | Our video is added to a copy of Apple's catalog, and Apple's extension plays it |
| Examples | [Phosphene](https://github.com/kageroumado/phosphene) 1.13.1, [Aerial](https://github.com/AerialScreensaver/Aerial) 4.2.1 (both MIT) | [Loomwall](https://github.com/vasuag09/Loomwall) 0.1.0, [LivePaper](https://github.com/Raunik2/LivePaper) 1.0.0 (both MIT) |
| Last change | 2026-12-19 and 2026-12-23 | 2026-12-02 and 2026-04-30 |
| macOS versions | 26 and 27 | Loomwall: 27, tested on 27.2 only. LivePaper: 26 |
| Reports from macOS 27 | Both have users there and fixed problems specific to it. None mentions 27.3 | Only by Loomwall's author. LivePaper has had no commit since April and has no reports at all |
| From macOS 26 to 27 | Kept working, with fixes | LivePaper's method has no effect any more, according to Loomwall |
| Changes system files | No | Yes: videos, preview pictures, a catalog and two hidden settings |
| Restarts `WallpaperAgent` | Sometimes, after an update of our app or when it is stuck | For each change |
| Signing | A signature is required. Ad hoc is enough on macOS 27.3.1 (Ran) | Nothing special |
| After a macOS update | The private interface can change. Phosphene needed four fixes for that between July and September 2026 | The hidden settings can disappear, and macOS can replace the catalog. Both projects contain code that puts their entries back |
| Known failures | A grey picture until `WallpaperAgent` restarts. Two memory problems in Aerial, see below | Few reports, because it has few users. The author did ten fast locks without a problem |
| Can show | Anything we draw | Videos only, converted to Apple's format first |
| Amount of code | Large: about 2,400 lines in Phosphene for the private interface alone, without the player | Small: about 300 lines in Loomwall, plus the converter |
| Undo | Choose another wallpaper | Delete the files and settings, then restart `WallpaperAgent` |

Both keep playing when the app is closed (Source).

### The private interface (Ran)

- The private framework loads. All 15 classes that Phosphene uses exist, and the fields it writes to are where it expects them.
- **The interface has grown.** An extension has to offer 22 methods on 27.3.1. Phosphene and Aerial offer 21. The new one, `restoreSelectedChoices`, is missing in the SDK for macOS 26.4 and present in the one for 27.3. `WallpaperAgent` already contains error messages about it. It hands over the list of chosen wallpapers and only wants to hear "done" or an error. What happens if an extension does not answer is unknown, so ours does.
- Between the SDKs for 26.4 and 27.3, 13 of 897 symbols of this framework disappeared and 285 were added. Between 15.4 and 26.4 it was 35 of 314, with 618 added. So what exists mostly stays, and a lot is added each year.
- macOS lists a private permission as required, `com.apple.private.wallpaper.extension`. Apple's own aerials extension runs here without it, and Aerial does not ask for it either. It is not enforced: our test extension runs without it.

### What has gone wrong for others (Source)

| Problem | State |
|---|---|
| macOS 27 beta: the second video that was chosen fell back to the default wallpaper | Fixed in Phosphene in July 2026 (#13) |
| macOS 26.6 remembers old preview tiles, and the app disappeared from System Settings | Fixed in Phosphene 1.4.1 |
| macOS 27 expects a new field. Without it, the settings page failed with two videos | Fixed in Phosphene 1.5 |
| After an update of the app the desktop stayed grey until `WallpaperAgent` was restarted | Aerial 4.2.0 restarts it by itself |
| macOS lost track of the extension, for example because of a deleted old copy of the app | Aerial 4.2.1 repairs it by itself |
| A display was switched off. macOS replaced it with an invisible one that took no pictures, and they piled up until the memory was full | Aerial #205: a test version fixed it for the reporter, the report is still open |
| With live streams, the video decoder's memory grew until the Mac crashed. A second time the Lock Screen froze for about a minute | Aerial #207, fixed in 4.1.12. KineticWall has no live streams |

### Route B in detail

- Loomwall writes its own catalog next to Apple's. Two hidden settings, `AerialManifestLocalPathOverride` and `AerialManifestForceLocal`, make Apple's extension read it. While they are set, no new aerials arrive from Apple.
- LivePaper edits Apple's own catalog and macOS's list of chosen wallpapers. Loomwall reports that editing the catalog does nothing on macOS 27.
- Checked here (Ran): the catalog has version 1 with 156 videos in 5 categories. All fields that the two projects write exist. macOS has one more, `group`, on 44 of the videos. Apple's extension still names both hidden settings. The installed Apple video is HEVC, 3840×2160, 240 frames per second.
- The video has to be converted to Apple's special form of HEVC, with several layers of frame rates in one file.
- The related trick of replacing one of Apple's videos is excluded: it would change files of macOS.

### Other routes, and why not

**A window above the Lock Screen.** Private functions can lift a normal window above the lock. [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow), [Bacheca](https://github.com/Bargi20/mac-lockscreen-widgets) and [Stanza](https://github.com/Rayhanson-Git/stanza) do that for widgets and lyrics. It needs no special signature, and the functions still exist here (Ran, none was called). But all three draw over the Lock Screen: a full-screen video would hide the clock and the password field. No project was found that shows something behind them.

**A screen saver.** This is the only public API nearby. It appears when the Mac has been idle for a while, with the lock above it. When you lock the Mac yourself, the system wallpaper is shown instead (Source: Aerial #152, on macOS 26.5.2, before Aerial changed to route A). It could be an addition later, but it is not a Lock Screen wallpaper.

## Signing

Today's ad hoc signature is enough on this Mac (Ran). An extension without any signature does not start (Source: Phosphene). A paid Apple Developer membership is needed only to give the app to others without a warning, so not before Phase 9. The extension needs only the sandbox and its folder setting, and neither requires Apple's approval ([technote TN3125](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles)).

App and extension don't use the extension's own folder to exchange files, as Phosphene does. Since macOS 27.0 that is silently refused unless the same developer team signed both parts. Today's signature names no team.

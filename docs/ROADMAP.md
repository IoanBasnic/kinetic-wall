# Roadmap

Step-by-step tasks for each phase of [BRIEF.md](BRIEF.md). The brief's "Done when" conditions apply in full. Progress is tracked in [STATUS.md](STATUS.md); evidence is in [FINDINGS.md](FINDINGS.md).

Every phase ends the same way: build, run tests, give the owner the manual checks, update STATUS.md, **stop for the OK**, then commit.

Phases 2 to 9 are outlines. Refine each into detailed tasks when it starts.

## Concerns about the brief

1. **The Lock Screen can break with any macOS update.** Both routes use undocumented behavior. Keep it optional, and never let another feature depend on it.
2. **The Lock Screen needs its own video renderer.** The Phase 1 player reportedly does not work inside a wallpaper extension. Solved in Phase 7 with a player of its own.
3. **`occlusionState` misses maximized windows.** Confirmed and solved in Phase 2 by also measuring window positions.
4. **The CPU target hides real cost.** Confirmed in Phase 2: most of the power goes into drawing frames, which shows up under WindowServer and the graphics chip.
5. **Signing.** No identity is installed. The app runs locally without a paid account. Only a download for others would need one.
6. **"Every display" cannot be tested on this Mac alone.** It has one display.

## Proposed file tree

```
KineticWall.xcodeproj/
KineticWall/
  App/               app entry, menus, commands, settings, login item, AppInfo.swift (the name constant),
                     Desktop (which wallpaper or playlist is on which display)
  MainWindow/        sidebar, SelectableGrid (with the arrow keys), tiles, filters, details, preview, welcome,
                     playlists page and editor, Discover page, Creator page with crop frame and trim bar
  WallpaperEngine/   WallpaperEngine, DisplaySurface, WallpaperWindow, Display, PerDisplay, DisplayChanges,
                     DisplayMonitor, Coverage, CoverageMonitor
  Renderers/         WallpaperRenderer, WallpaperRenderers (picks the right one), VideoRenderer, VideoPlayback, VideoFile
    Scenes/          WallpaperScene (what there is), SceneGraphics (draws a moment), SceneRenderer (moves it),
                     ScenePointer (pure logic), and the shaders of each scene
  PlaybackPolicy/    PlaybackPolicy, SystemStateMonitor, PowerSource, ScreenLock, NotificationObserver
  Library/           Library, Wallpaper and LibrarySchema (the database), files, import, thumbnails, color, filter
  Playlists/         Playlist (the database), PlaylistPlan (when to change, pure logic), PlaylistPlayer (the timer)
  Creator/           VideoEdit (what is cut out, pure logic), EditedVideo (its frames), VideoExport, LoopFinder,
                     VideoEditor (what is being edited), EditPreview, WallpaperMetadata
  LockScreen/        LockScreenProvider (the protocol), LockScreen (its state for the settings), WallpaperExtension,
                     LockScreenPreparation (fills the shared folder), SystemWallpaper (for Restore Original)
  AppIcon.icon/      for Icon Composer
  Assets.xcassets/
LockScreenExtension/ the program that macOS starts for the Lock Screen: its answers, surfaces, player and tile
KineticWallTests/    one folder per module
Scripts/             test video generator, install script
docs/
CLAUDE.md
```

Folders are enough to separate modules at first. The Lock Screen extension is a target of its own and shares `PlaybackPolicy`. The Creator is a separate folder because the brief's module table does not place it.

## Phase 1: Desktop engine

Built and approved by the owner on 2026-12-24. Checks marked *by hand* were left to the owner, who did not list single results. Repeat them after changes to windows or displays.

- [x] **1.1 Project setup.** macOS only, target 26.0, sandbox off, hardened runtime on, Swift 6, test target, `.gitignore`. The bundle identifier is still a placeholder (Q2).
- [x] **1.2 Name constant.** `AppInfo`; a test fails if it differs from the project settings.
- [x] **1.3 Test videos.** `Scripts/make-test-videos.sh` writes two numbered 4K HEVC clips to `TestMedia/`.
- [x] **1.4 Display identity.** The UUID is the same in every run and equals the one macOS uses in its own wallpaper settings.
- [x] **1.5 Wallpaper window.** Checked with the window server: below the icons, and clicks pass through.
- [x] **1.6 Renderer.** Loop measured on screen at 4K without blank frames. The occasional skipped frame was fixed in Phase 2.
- [x] **1.7 Engine.** One window and renderer per display. Display changes are tested with pretend displays.
- [x] **1.8 Display changes, sleep and wake.** Tested with simulated events. *By hand: real sleep, resolution, second display.*
- [x] **1.9 Menu bar.** Pause, resume and next are tested through an invisible copy of the menu. *By hand: the real menu, including Open and Quit.*
- [x] **1.10 Cleanup.** 110 changes at 4K: no leaks, and every player, window and renderer is freed. Memory levels off after about 300 changes.

### Manual checks for the owner

Run the app from Xcode with ⌘R, then choose both clips in `TestMedia/`.

1. **Loop:** watch the hand on the dial pass twelve o'clock. It should not hesitate.
2. **Desktop:** click, drag and right-click icons and widgets.
3. **Menu bar item:** Pause, Resume, Next Wallpaper, Open, Quit.
4. **Main window:** close it. The wallpaper stays. Click the Dock icon and it returns.
5. **Spaces:** switch Spaces, open Mission Control and try Stage Manager. The video should be on every Space.
6. **Menu bar text:** is it readable over the video? macOS may pick its color from the system wallpaper.
7. **Sleep:** let the Mac sleep and wake it. The video should continue.
8. **Resolution:** change it in System Settings > Displays and change it back. The video should fill the screen each time.
9. **Second display:** connect, rearrange and disconnect it. Each display should have one wallpaper, and none should be left over.

## Phase 2: Power and performance

Built and approved by the owner on 2026-12-24. No results for the checks marked *by hand* were reported. All figures are in [FINDINGS.md](FINDINGS.md).

- [x] **2.1 Policy.** `PlaybackPolicy` is pure logic. A test compares all 3,072 combinations with a table written by hand.
- [x] **2.2 Monitors.** Power source, Low Power Mode, heat, sleep, display sleep, lock and fast user switching. *By hand: the real events.*
- [x] **2.3 Coverage.** Window positions, plus `occlusionState` for full-screen apps and the screen saver. Checked in the running app with Show Desktop: it plays again after 0.25 s. *By hand: full-screen app, screen saver.*
- [x] **2.4 Reduced quality.** At most 15 frames per second. Saves about a third of the drawing work, for the graphics chip and for macOS.
- [x] **2.5 Shared decoding.** One player for all displays with the same video: 3.3% CPU for two displays instead of 5.5%. *By hand: a real second display.*
- [x] **2.6 Loop.** Repetitions inside one timeline: the last frame stays exactly one frame, even on a busy Mac.
- [x] **2.7 Long run.** 61 minutes of playback and 358 changes in 12 minutes, on 2026-12-25. Memory stays level.

### Manual checks for the owner

Run the app with ⌘R and choose a video. Open Activity Monitor and search for KineticWall.

1. **Covered:** maximize a window. CPU drops to about 0.1%.
2. **Show Desktop:** press F11 or spread thumb and three fingers. The video moves at once.
3. **Full-screen app:** enter and leave full screen. The video continues afterwards.
4. **Lock and unlock** with ⌃⌘Q. The video continues after unlocking.
5. **Unplug the Mac:** the video shows fewer frames, and the menu bar menu says "Reduced quality to save battery". Plug in again and it is smooth.
6. **Settings (⌘,):** try "Pause" and "Keep playing" while on battery.
7. **Low Power Mode:** turn it on while plugged in. The menu says "Reduced quality in Low Power Mode".
8. **Second display:** both show the same video in step.

## Phase 3: Library and main window

Built and approved by the owner on 2026-12-24. No results for the checks marked *by hand* were reported. All figures are in [FINDINGS.md](FINDINGS.md).

- [x] **3.1 Storage.** SwiftData with a versioned schema. A library written by this version is stored as a test file, so that later versions stay able to read it.
- [x] **3.2 Import.** Copies files off the main thread. Unreadable files are listed with a reason. Videos without a database entry are found again at launch.
- [x] **3.3 Metadata.** Resolution, duration, frame rate, creator if the file names one, thumbnail, main color. Style and mood are chosen by hand.
- [x] **3.4 Window.** Sidebar, grid, preview under the pointer, details. Discover, Browse, Playlists and Creator only say that they aren't built yet.
- [x] **3.5 Search.** Text, style, color, mood, resolution and creator combined; favorites.
- [x] **3.6 Displays.** One wallpaper for all or one for each, remembered by display UUID. *By hand: a real second display.*
- [x] **3.7 Settings.** Open at login, storage used, clear cache. *By hand: open at login.*
- [x] **3.8 1,000 items.** 0 to 0.3% late frames, also in a full-screen window. *By hand: with a trackpad.*

### Manual checks for the owner

1. **Add videos** with the + button, with ⌘O, and by dragging them from Finder onto the window. Also drop a file that is no video.
2. **Grid:** rest the pointer on a tile until it plays. Click it for the details, and change title, style and mood.
3. **Set Wallpaper**, then try ⌘P (pause) and ⇧⌘N (next).
4. **Scroll** with the trackpad.
5. **Search and filter**, for example a color together with a creator.
6. **Quit and open again:** wallpaper, page, window position and your changes are the same.
7. **Delete** a wallpaper. Its video is in the Trash, and your original file is untouched.
8. **Open at login (Settings, ⌘,):** turn it on, then log out and in. Only the wallpaper should appear, without the window. macOS registers exactly the copy you started, so turn it off again if that is a build from Xcode.
9. **Second display:** right-click a wallpaper, choose Set Wallpaper and one of the displays. Unplug it and plug it in again.

## Phase 4: Playlists

Built and approved by the owner on 2026-12-25. No results for the checks marked *by hand* were reported. Measurements are in [FINDINGS.md](FINDINGS.md).

- [x] **4.1 Playlists.** Create, edit, reorder and delete. Each display can have its own playlist or a single wallpaper. The database has a second version, and libraries of the first one are upgraded.
- [x] **4.2 Scheduler.** `PlaylistPlan` is pure logic. Clock, time zone and random source come from outside.
- [x] **4.3 Rules.** An interval from a minute to a day, set times, shuffle where every wallpaper has its turn before one comes back, and playlists of all wallpapers with a mood.
- [x] **4.4 Crossfade.** One second. Nothing fades while the wallpaper is paused or covered.
- [x] **4.5 Sleep and clock.** After sleep, a lock or a pause, at most one change follows. Every clock change of three years is tested for eight places. *By hand: real sleep.*

### Manual checks for the owner

1. **New playlist:** open Playlists, press +, choose "With Chosen Wallpapers", add a few and give it a name.
2. **Reorder** the wallpapers by dragging them. Remove one.
3. **Watch it change:** choose "Every minute" and press "Play on Desktop". Show the desktop and wait for the crossfade.
4. **Shuffle** and "Next Wallpaper" (⇧⌘N or the menu bar): nothing comes twice in a row.
5. **Set times:** choose "At set times" and give one wallpaper the next full minute.
6. **Mood:** give some wallpapers a mood in their details, then make a playlist with that mood.
7. **Pause** (⌘P) for longer than the interval: nothing changes. After resuming it changes once.
8. **Sleep:** let the Mac sleep for a few minutes with "Every minute". After waking up it changes once.
9. **Restart the app:** the playlist goes on where it was.
10. **Second display:** give it another playlist, with the menu next to "Play on Desktop".

## Phase 5: Creator

Built and approved by the owner on 2026-12-25. No results for the checks marked *by hand* were reported. Measurements are in [FINDINGS.md](FINDINGS.md).

- [x] **5.1 Editor and live preview.** `VideoEdit` is pure logic: trim, shape, position, zoom, loop point and speed, always in whole frames. The preview plays the same frames that are exported. "Find Loop Point" looks for the best moment within two seconds.
- [x] **5.2 Crossfaded loop.** What came after the last frame in the original fades out over the first frames, so the movement continues across the loop.
- [x] **5.3 Export.** HEVC with the hardware encoder, up to 4K. Progress and Cancel are visible on every page. One minute of 4K takes 22 seconds.
- [x] **5.4 Saving.** Title, creator, style, mood and thumbnail; the color is found automatically. *By hand: a real iPhone video, two-finger zoom.*

### Manual checks for the owner

1. **Open a video:** Creator, Choose Video…, or drop one from Finder onto the page. Also try one from an iPhone.
2. **Position:** drag the bright part of the picture. Zoom with the slider and with two fingers. Choose another shape.
3. **Trim:** drag both handles below the picture. Meanwhile the exact frame is visible. The arrows next to the times move by one frame.
4. **Loop:** press Find Loop Point, then Show Loop. If the jump is visible, try a crossfade of one or two seconds.
5. **Speed:** try 0.5× and 2×.
6. **Save (⌘S):** set a title and a mood, choose the thumbnail with "Use Current Picture", and save. Change to another page while it saves. Cancel once.
7. **Set Wallpaper:** the result looks like the preview, sharp and in the right colors.
8. **Edit a Copy…:** right-click a wallpaper in the library.

## Phase 6: Animated and interactive scenes

Built and approved by the owner on 2026-12-25. No results for the manual checks were reported. Measurements are in [FINDINGS.md](FINDINGS.md).

- [x] **6.1 Metal renderer.** `SceneRenderer` stands behind the same protocol as a video. Each scene has its own limit: 30 frames per second, or 60 for the rain.
- [x] **6.2 Three scenes.** Color Drift (flowing colors), Fireflies (a meadow at dusk) and Night Rain (a wet street). Each one depends only on the time and the pointer, so it can be paused, drawn as a thumbnail and tested.
- [x] **6.3 Pointer.** It works without the Accessibility permission, confirmed with a program that never had it. Clicks still go to the desktop.
- [x] **6.4 Power.** The same pause rules as for videos. On battery 15, 20 or 30 frames per second, checked on battery. At 30, a scene costs the graphics chip about as much as a 4K video.
- [x] **6.5 In the app.** The Discover page offers the scenes. In the library they are normal wallpapers, with favorites, moods, playlists and displays.

### Manual checks for the owner

1. **Discover:** all three scenes move. Rest the pointer on each one.
2. **Set Wallpaper**, then show the desktop with F11 or by spreading thumb and three fingers.
3. **Pointer on the desktop:** colors bend, fireflies gather and the grass makes way, and the rain bursts on your umbrella.
4. **Desktop icons:** click, drag and right-click them while a scene plays.
5. **Leave the pointer alone** for ten seconds. The scene goes back to itself.
6. **Unplug the Mac:** the menu bar menu says "Reduced quality to save battery". The scene still looks smooth enough.
7. **Pause** (⌘P), cover the desktop with a window, lock and unlock: as with videos.
8. **Playlist** with a scene and a video, every minute: they fade into each other.
9. **Library:** delete a scene, and add it again from Discover.
10. **Second display:** a different scene on each one.

## Phase 7: Lock Screen (experimental)

Built and approved by the owner on 2026-12-25. [LOCK-SCREEN.md](LOCK-SCREEN.md) explains how it works.

- [x] 7.0 Choose an Apple wallpaper first, so that there is a sound state to go back to
- [x] 7.1 Written investigation for macOS 27.3.1, without code
- [x] 7.2 **Owner decides on the route**: route A, on 2026-12-25
- [x] 7.3 Smallest possible extension in a test app with its own name. **Its color reached the Lock Screen**, with today's signature. The test app is deleted
- [x] 7.4 `LockScreenProvider`, off by default and labeled experimental. App and extension check the macOS version, the classes, all 22 questions and the positions of fields first. Any difference switches it off with a message
- [x] 7.5 Still picture and video in the extension, read from the shared folder. It plays only while locked and hands over at most one second in advance. Checked with a stand-in for macOS and in recordings. *By hand: the real Lock Screen*
- [x] 7.6 Restore Original. A still picture comes back by itself. For Apple's moving wallpapers the app opens System Settings, because the alternative would be to rewrite macOS's list of wallpapers. *By hand*
- [x] 7.7 Acknowledgements with the MIT notices of Phosphene and Aerial
- [x] 7.8 **The owner's checks**, below. The owner reported "phase 7 works", without single results. The log of this Mac showed no lock with the real extension until then, so go through the list once the app is in daily use

### Manual checks for the owner

1. **Turn it on.** Run the app from Xcode with ⌘R and set a video as the wallpaper. In Settings (⌘,) turn on "Show my wallpaper on the Lock Screen", click "Open Wallpaper Settings…" and choose "Current Wallpaper" under "KineticWall". The tile can take a minute to appear after the first build.
2. **Lock** with ⌃⌘Q. The video should play behind the clock. After unlocking, the desktop should look as before.
3. **Ten times**, some short and some longer than the video, so that it starts over at least once.
4. **Dark display:** lock, wait until the display goes dark, and wake it. The video should play again.
5. **Another wallpaper:** choose one, then lock. A scene should appear as a still picture.
6. **Without the app:** quit KineticWall and lock. The video should still play.
7. **Restart** the Mac, log in, and lock.
8. **Restore Original** in the settings. Your earlier picture should be back on the Lock Screen, and on the desktop after quitting KineticWall.
9. **After a new build:** turn it on again, press ⌘R after any change of the code, and lock. If the Lock Screen is grey, use "Restart Wallpaper Service…" in the settings.
10. When convenient: a second display, and a display that is switched off for an hour while the Mac is locked.

If something is wrong, the log says why: `/usr/bin/log show --last 10m --info --predicate 'category == "lockscreen"'`.

## Phase 8: Discover, without a community

The owner decided on 2026-12-25 that the app stays local: no cloud, no server, no network access. Everything in the brief's Phase 8 that needs CloudKit is dropped: browsing, downloading, submitting, reporting, moderation, and collections that change without an app update.

- [x] 8.1 The placeholder page "Browse" is gone. "Discover" stays and offers the scenes that come with the app
- [x] 8.2 No network access, checked in the source and in the finished programs

## Phase 9: Release, for local use

Built on 2026-12-25. The owner wanted Phases 8 and 9 without questions in between, and an app that stays local. Whatever only matters for giving the app to others is therefore left out: Developer ID signing, notarization, a DMG and automatic updates.

- [x] 9.1 **Icon:** a wall of nine panels that turn one after the other, drawn for this app. **First start:** a short welcome that leads to a scene or to the user's videos, once and from the Help menu
- [x] 9.2 **Empty and error states:** all looked at. New: a hint in the details when the file of a wallpaper is missing
- [x] 9.3 **Keyboard:** every page. The arrow keys move through the grids, and menu commands act on what is highlighted
- [x] 9.4 **VoiceOver:** every control has a name. Checked with the interface that VoiceOver uses, not by listening. *By hand*
- [x] 9.5 **Reduce Motion:** wallpapers, previews and the Lock Screen stand still, with an exception in the settings. *By hand: the real setting*
- [x] 9.6 **Light and dark:** pictures of all pages in both
- [x] 9.7 **Final identifier** `local.kineticwall`, in place of Xcode's placeholder
- [x] 9.8 An install script, which the DMG of version 1.0 has replaced, and `README.md`
- [x] 9.9 No personal data or credentials in the files and in the history, except the name and address of the author that git stores with each commit

### Manual checks for the owner

1. **Install** the app and open it from Applications. The welcome should appear.
2. **First wallpaper:** "Choose a Scene", then set one. Add a video as well.
3. **Keyboard:** in the library, use the arrow keys, Return, Escape and ⌘Return without touching the mouse.
4. **Login:** turn on "Open at login" and restart. Only the wallpaper should appear.
5. **Lock Screen:** the [checks of Phase 7](#phase-7-lock-screen-experimental).
6. **Reduce Motion:** turn it on in System Settings > Accessibility > Motion. The wallpaper should stop, and KineticWall's settings should offer "Move wallpapers anyway".
7. **VoiceOver** (⌘F5), if you use it: walk through the library and set a wallpaper.

## Version 1.0

Requested on 2026-12-26: the app is good as it is, and now it should become a first public version. People should install it from a DMG, connect their own sources of wallpapers, and understand the app at once. Everything that was downloaded stays on the Mac and works without the internet.

### Phase 10: Ready for the public

- [x] 10.1 No mention of other wallpaper apps, except the credits for the two projects whose findings made the Lock Screen possible
- [x] 10.2 MIT license, contributing guide, README for users
- [x] 10.3 The status document without the diary of the development

### Phase 11: Connectors

A connector lets the app look into a source of wallpapers. The user picks some, and the app downloads them into the library. Until someone adds a connector, the app makes no network request at all. [CONNECTORS.md](CONNECTORS.md) explains them.

- [x] 11.1 Foundation: one protocol for all sources, the list of connections, keys in the keychain, one place for all network requests
- [x] 11.2 S3 storage: Amazon S3 and everything that speaks its language, such as Cloudflare R2, Backblaze B2 and MinIO. Public buckets work without keys. *By hand: a real account*
- [x] 11.3 Web API: a simple JSON format of our own, or any other API by naming its fields. With search, pages, and the key in a header or in the address
- [x] 11.4 NASA: works at once, without an account
- [x] 11.5 Pixabay, with the user's own free key. *By hand: a real key*
- [x] 11.6 Pages: add, try, edit and remove a connector, browse, search, load more, details with a moving preview and a choice of versions
- [x] 11.7 Downloads with progress, cancel and resume. The library remembers where a wallpaper comes from (database version 3)

### Phase 12: Tour and explanations

- [x] 12.1 A guided tour at the first start: it points at each part of the window and says what it is for. Also in the Help menu
- [x] 12.2 An info button on every page, with the same words

### Phase 13: Installing

- [x] 13.1 `Scripts/make-dmg.sh` makes the DMG. Drag the app into Applications, and that's it
- [x] 13.2 The DMG replaces the install script. The app notices when it is opened from the DMG and says what to do
- [x] 13.3 Choosing the tile in System Settings turns the Lock Screen feature on by itself

### Phase 14: Publishing

- [x] 14.1 Version 1.0. The app was started from its DMG with a home folder of its own. All tests pass, except for nine on-screen tests that have to be repeated: a full-screen app was in front all the time, and with it the version before fails in the same nine
- [x] 14.2 The public history starts with version 1.0, without the owner's e-mail address
- [x] 14.3 The DMG doesn't tell who built it. `make-dmg.sh` checks that
- [x] 14.4 Published on GitHub on 2026-12-26, with the DMG as release 1.0

### Phase 15: Desktop and Lock Screen in one place

Requested on 2026-12-26: choosing a wallpaper for the Lock Screen should be as easy as for the desktop, without going through settings. The extension behind it stays as it is.

- [x] 15.1 The Lock Screen can have a wallpaper of its own, or follow the desktop
- [x] 15.2 The page "My Screens" shows both side by side, with a picker for each and a switch for the same on both
- [x] 15.3 "Set Desktop", "Set Lock Screen" and "Set Both" for every wallpaper: in its details, in the context menu, on the Discover page, in connectors, in the menu bar and with the keyboard
- [x] 15.4 A guide for the one step in System Settings, which notices by itself when it is done
- [x] 15.5 After an update, the app asks once whether it may refresh the Lock Screen

### Phase 16: The README as a product page

Requested on 2026-12-28, with the owner's own instructions: short and true sentences, one world for all pictures, and the real interface instead of mockups.

- [x] 16.1 Every sentence checked against the code and the measurements
- [x] 16.2 One place in the mountains for all pictures, from sunrise to night. Drawn in code
- [x] 16.3 The real interface with a pretend library, at four times its size
- [x] 16.4 `./Scripts/pictures/make.sh` makes all pictures again
- [x] 16.5 The owner has seen the page. It is published together with the tools for its pictures

### Manual checks

1. **Two different wallpapers:** under "My Screens", choose another one for the Lock Screen, and lock the Mac with ⌃⌘Q. Then turn on "Use the same wallpaper for both", and lock again.
2. **Install:** open the DMG. The window should show the app, an arrow and Applications. Drag, open, and take the tour.
3. **NASA:** Connectors > NASA > Connect. Search for something, open a video, and click "Set Wallpaper".
4. **Pixabay and S3**, if you have a key: the same. A wrong key should be explained.
5. **Without the internet:** turn Wi-Fi off. Everything in the library should work as before, and a connector should say what is wrong.
6. **An interrupted download:** turn Wi-Fi off for a few seconds during a large one. It should go on by itself.
7. **The guide:** turn the Lock Screen off under "My Screens", choose another wallpaper in System Settings, and click "Set Up…". The guide should say that it is ready as soon as you have chosen "Current Wallpaper".
8. **After the next update** with a connector that has a key: macOS should ask for the password once.

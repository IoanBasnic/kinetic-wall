# Status

Last updated: 2026-12-28

**Now:** version 1.0, the first public version. Published on GitHub on 2026-12-26, with the DMG as a release.
**Next step:** the owner tries two different wallpapers, the first manual check in [Phase 15](ROADMAP.md#phase-15-desktop-and-lock-screen-in-one-place). After that, there is no plan until new ideas come.

## Phases

| Phase | State |
|---|---|
| 1. Desktop engine | Done on 2026-12-24 |
| 2. Power and performance | Done on 2026-12-24 |
| 3. Library and main window | Done on 2026-12-24 |
| 4. Playlists | Done on 2026-12-25 |
| 5. Creator | Done on 2026-12-25 |
| 6. Animated scenes | Done on 2026-12-25 |
| 7. Lock Screen | Done on 2026-12-25 |
| 8. Discover | Done on 2026-12-25, without the community library of the brief |
| 9. Release for local use | Done on 2026-12-25 |
| 10. Ready for the public | Done on 2026-12-26 |
| 11. Connectors | Done on 2026-12-26 |
| 12. Tour and explanations | Done on 2026-12-26 |
| 13. Installing | Done on 2026-12-26 |
| 14. Publishing | Done on 2026-12-26 |
| 15. Desktop and Lock Screen in one place | Done on 2026-12-26 |
| 16. The README as a product page | Done on 2026-12-28 |

## Known issues

- **Videos longer than 10 minutes** can skip one frame each time they start over. Shorter ones are repeated inside one timeline, which avoids that.
- **The Creator's preview can stay empty.** If a video is open there, and the window is closed and opened again, only the filmstrip appears. Going to another page and back brings the preview back. Found on 2026-12-28 with a stand-in for the window, and seen in a log: SwiftUI makes the page twice when the window opens. The first one disappears after the second has appeared, and `onDisappear` stops the preview that both share.
- **The Creator makes normal videos out of HDR ones.** Very bright parts lose their extra brightness, which would dazzle on a desktop anyway.
- **Quitting stops an export and downloads,** after a question. Nothing unfinished stays in the library, but they have to be started again.
- **The same scene on two displays** runs independently on each, so it costs twice as much. Videos share one player.
- **The Lock Screen is an experiment.** macOS has no official way to do this, so any update of macOS can break it. After an update of the app, macOS may go on using the version before. The app therefore asks once whether it may refresh the Lock Screen.
- **Only videos and scenes can be wallpapers.** Photos can't be used yet, not even for the Lock Screen alone.
- **The Lock Screen has one wallpaper for all displays** if it has one of its own. Otherwise each display shows the same as its desktop.
- **The tile "KineticWall" is always in System Settings.** Until the app has prepared a wallpaper, it shows a calm blue picture.
- **After the app was moved,** for example from Xcode's folder to Applications, "KineticWall" can be missing in System Settings until "Restart Wallpaper Service…" is used.
- **Settings, "Open at login" and the choice in System Settings belong to the identifier** `local.kineticwall`. Changing it resets them. The library stays, because its folder is named after the app.
- **S3 storage with a key was not tried with a real account yet.** Reading a public bucket at Amazon works. The signatures match Amazon's published examples and an independent imitation of S3, also for names with spaces and umlauts. Pixabay was only tested with answers shaped like the ones in its documentation, because nobody had a key.
- **After an update, macOS asks for the password** before the app may read the keys of connectors. Without a developer certificate, each version looks like a new app to the keychain.
- **Power for the whole Mac** was not measured. The figures cover this app, its decoder, the graphics chip and macOS's window drawing.

## Open questions for the owner

| # | Question | Needed by | Suggested answer |
|---|---|---|---|
| Q3 | Is a second display available? Everything about several displays, including the display picker, was only tested with pretend displays. | When convenient | Any monitor, or an iPad through Sidecar |

## Decisions

| Date | Decision | State |
|---|---|---|
| 2026-12-24 | The app is named `KineticWall`, replacing the brief's working name `LiveWall`. Media goes in `~/Library/Application Support/KineticWall/` | **Decided by the owner** |
| 2026-12-24 | The app is for the owner's own use and may be open-sourced. No payments, licensing, trials or locked features: everything is available. This replaces the paid licensing question in the brief's Phase 9 | **Decided by the owner** |
| 2026-12-24 | Reuse the existing `KineticWall.xcodeproj` instead of creating a project | Applied in Phase 1 |
| 2026-12-24 | Swift 6 language mode, macOS only, deployment target 26.0, sandbox off | Applied in Phase 1; platform, target and sandbox come from the brief |
| 2026-12-24 | Play only a video's picture track instead of muting its sound. Muted sound keeps the Mac awake and can freeze the loop, see FINDINGS.md | Applied in Phase 1 |
| 2026-12-24 | The app shows a Dock icon as well as the menu bar item | Applied in Phase 1 |
| 2026-12-24 | Lock detection uses an undocumented notification, isolated in `ScreenLock.swift`, although the brief keeps undocumented behavior in `LockScreen` | Applied in Phase 2 |
| 2026-12-24 | "Reduced quality" means at most 15 frames per second at full resolution. Drawing frames costs the most power, and a lower resolution saves little | Applied in Phase 2 |
| 2026-12-24 | On battery the default is reduced quality. Low Power Mode and a hot Mac also reduce quality; a critically hot Mac pauses | Applied in Phase 2; the owner can change the battery setting |
| 2026-12-24 | A wallpaper counts as covered when windows hide 95% of the desktop without the menu bar and Dock | Applied in Phase 2 |
| 2026-12-24 | Displays that show the same video share one player | Applied in Phase 2, because it nearly halves the cost of a second display |
| 2026-12-24 | The library keeps its own copy of each video, under its original name in a folder of its own. On the same disk a copy takes no extra space, and the videos can be found again without the database | Applied in Phase 3 |
| 2026-12-24 | Videos without a database entry are added again at launch, without their favorites and descriptions | Applied in Phase 3 |
| 2026-12-24 | "Set Wallpaper" changes all connected displays. Choosing a single display makes the displays independent. A display that is unplugged keeps its wallpaper for later | Applied in Phase 3 |
| 2026-12-24 | Deleting moves the library's copy to the Trash. The original file is never touched | Applied in Phase 3 |
| 2026-12-24 | Tiles in the grid are not real buttons, because buttons made scrolling stutter | Applied in Phase 3; keyboard access follows in 9.2 |
| 2026-12-24 | At login only the wallpaper appears, without the window | Applied in Phase 3 |
| 2026-12-25 | However much time has passed, a playlist changes at most once: after sleep, a lock, a pause or a restart | Applied in Phase 4 |
| 2026-12-25 | A pause by the user also stops playlists. "Next Wallpaper" still works | Applied in Phase 4 |
| 2026-12-25 | On the day the clock changes, a set time that is skipped comes at the next existing minute, and one that exists twice counts once | Applied in Phase 4 |
| 2026-12-25 | Deleting a playlist that is on the desktop keeps its current wallpaper there | Applied in Phase 4 |
| 2026-12-25 | Wallpapers fade into each other for one second, without a setting | Applied in Phase 4 |
| 2026-12-25 | The Creator uses whole frames, never more than the original has and at most 60 per second. A smaller original is never enlarged | Applied in Phase 5 |
| 2026-12-25 | The export needs the hardware encoder. Without it there is an error instead of a very slow export | Applied in Phase 5 |
| 2026-12-25 | Export quality 0.75: 47.5 dB on a real 4K clip, with a smaller file than the original | Applied in Phase 5 |
| 2026-12-25 | A video longer than a minute opens with its first 30 seconds selected. The shape is that of the first display | Applied in Phase 5 |
| 2026-12-25 | The moment of the thumbnail is stored in the video file. The database needs no new version, and the choice survives clearing the cache | Applied in Phase 5 |
| 2026-12-25 | After saving, the video stays open in the Creator, so that a variant can be saved as well | Applied in Phase 5 |
| 2026-12-25 | Scenes are normal wallpapers in the library, each with a tiny file such as `rain.scene`. The database needs no new version | Applied in Phase 6 |
| 2026-12-25 | The Discover page offers the scenes. None is added to the library by itself | Applied in Phase 6 |
| 2026-12-25 | macOS compiles the shaders when a scene is first used. Xcode's own compiler is an extra download, and without it `.metal` files would break the build for everyone | Applied in Phase 6 |
| 2026-12-25 | At most 30 frames per second for slow scenes and 60 for the rain. On battery 15, 20 and 30 | Applied in Phase 6 |
| 2026-12-25 | A scene forgets the pointer after ten seconds without a movement | Applied in Phase 6 |
| 2026-12-25 | Lock Screen through a wallpaper extension (route A), starting with a test that only shows a color. This answers Q5 | **Decided by the owner** |
| 2026-12-25 | The extension plays only while the Mac is locked, and rests after 30 minutes without a break. On the desktop it is a still picture, because the app's window covers it | Applied in Phase 7 |
| 2026-12-25 | App and extension share a folder that the extension may only read. The app puts a copy of the video there, which takes no extra space on the same disk | Applied in Phase 7 |
| 2026-12-25 | Scenes appear on the Lock Screen as a still picture | Applied in Phase 7; moving scenes are possible later |
| 2026-12-25 | Restore Original brings back a still picture by itself and opens System Settings for Apple's moving ones. macOS's own list of wallpapers is never rewritten | Applied in Phase 7 |
| 2026-12-25 | The app restarts macOS's wallpaper service only when the user clicks the button and confirms | Applied in Phase 7 |
| 2026-12-25 | Test and trial builds have an identifier of their own, so that macOS never starts them instead of the owner's copy | Applied in Phase 7 |
| 2026-12-25 | No cloud and no server of our own. The community library of the brief's Phase 8 is dropped, and with it the questions about a paid account (Q4) and hosting (Q6) | **Decided by the owner** |
| 2026-12-25 | The final identifier is `local.kineticwall`. It answers Q2: it names no person and can belong to nobody else, because `.local` is no internet domain | Applied in Phase 9; the owner can still change it, which resets the settings |
| 2026-12-25 | The icon shows a wall of nine panels that turn one after the other | Applied in Phase 9 |
| 2026-12-25 | With "Reduce motion", wallpapers stand still unless the user makes an exception in the settings | Applied in Phase 9 |
| 2026-12-25 | The grid as a whole has the keyboard focus and moves a selection. Single tiles with a focus of their own would make scrolling stutter | Applied in Phase 9 |
| 2026-12-26 | Version 1.0 is a public open source app that is installed from a DMG. This replaces the install script | **Decided by the owner** |
| 2026-12-26 | Connectors may use the network, and nothing else may. This replaces "no network access" from the day before | **Decided by the owner** |
| 2026-12-26 | No Developer ID and no notarization, because both need a paid account. macOS therefore asks other people once before it opens the app. The DMG and the README say what to do | Applied in version 1.0 |
| 2026-12-26 | NASA, Pixabay, S3 storage and any web API. Pexels is left out, because its terms forbid wallpaper apps | Applied in version 1.0 |
| 2026-12-26 | All keys share one entry in the keychain. After an update macOS asks for the user's password once for each entry | Applied in version 1.0 |
| 2026-12-26 | Two downloads at the same time. The app suggests the best version of a video below 300 MB | Applied in version 1.0 |
| 2026-12-26 | Choosing the tile in System Settings turns the Lock Screen feature on. Before, people saw a blue picture until they found the switch in the app | Applied in version 1.0 |
| 2026-12-26 | Desktop and Lock Screen can be chosen in the app, the same or different, without going through settings | **Decided by the owner** |
| 2026-12-26 | "Set Desktop", "Set Lock Screen" and "Set Both", as people know it from the iPhone. "Set Desktop" leaves the Lock Screen as it is. The page "My Screens" has a switch that keeps both the same, also when the desktop changes by itself | Applied in version 1.0 |
| 2026-12-26 | After an update, the app asks once whether it may restart the wallpaper service. It never does so by itself | Applied in version 1.0 |
| 2026-12-26 | Git ignores keys, logs, crash reports, videos and the personal settings of tools, for everyone who works on the project. A video that really belongs in the repo needs `git add -f` | **Requested by the owner** |
| 2026-12-28 | The README is a small product page with drawn landscapes through one day and the real interface in front of them. It replaces the three screenshots. The tools for the pictures are public too | **Decided by the owner** |
| 2026-12-26 | The project is on GitHub. The DMG is attached to a release there, not stored with the code | **Decided by the owner** |
| 2026-12-26 | The public history starts with version 1.0. What came before stays private, because it contains the owner's e-mail address. Public commits name only the owner, who is responsible for the code, with the private address that GitHub gives to each account | **Decided by the owner** |
| 2026-12-26 | Release builds don't measure test coverage, and the DMG has no entries for debuggers, because they contain the folders of the person who built it. The names of functions stay in for crash reports | Applied in version 1.0 |
| 2026-12-26 | Everyone sees the welcome with the tour once, also those who used an earlier version | Applied in version 1.0 |
| 2026-12-26 | MIT license, as for the two projects whose findings the Lock Screen uses. This answers Q7. The copyright line names "the KineticWall contributors", so that no personal name is needed | Applied in version 1.0; the owner can still change it before publishing |

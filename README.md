# KineticWall

<img src="docs/icon.png" width="128" alt="">

Moving wallpapers for the Mac: your own videos, videos from places that you connect, or scenes that your Mac draws live. Free, open source, and without an account.

<img src="docs/pictures/library.png" alt="The library: scenes and videos side by side, with search and filters">

| One wallpaper for the desktop, another for the Lock Screen | Making a wallpaper from your own video |
|---|---|
| <img src="docs/pictures/my-screens.png" alt="My Screens: the desktop and the Lock Screen side by side, each with a button to change it"> | <img src="docs/pictures/creator.png" alt="The Creator: a video with handles for trimming, and settings for the loop, the speed and the shape"> |

The scenes in the first row of the library come with the app. The other wallpapers are only examples.

## What it does

- **Plays videos behind your desktop icons**, on every display and every Space, without a gap when they start over.
- **Comes with three scenes** that react to the pointer: Color Drift, Fireflies and Night Rain.
- **Connects other sources:** NASA's film library, Pixabay, your own S3 storage, or any web API. What you pick is downloaded once and then works without the internet. [More about connectors](docs/CONNECTORS.md)
- **Desktop and Lock Screen in one place:** choose a wallpaper for each, or the same for both. The Lock Screen is still experimental, and off until you want it.
- **Keeps a library** with search, filters, favorites and moods. Each display can have its own wallpaper.
- **Changes by itself** with playlists: every few minutes, at set times of the day, shuffled, or by mood.
- **Makes wallpapers from your videos.** The Creator trims, crops, finds a good loop point and can fade the end into the beginning.
- **Is careful with power.** It pauses while you can't see the wallpaper and shows fewer frames on battery. A 4K video takes about 3% of one processor core, including the decoder.
- **Respects your settings:** Reduce Motion, VoiceOver, light and dark appearance, and full control with the keyboard.

## Install

You need a Mac with Apple silicon and macOS 26 or later.

1. Download `KineticWall-….dmg` from the [releases](../../releases) of this project. Open it, and drag KineticWall into Applications.
2. Open it there. A short tour shows you around.

**The first time, macOS may say that it can't check the app.** That is because KineticWall has no paid Apple developer account behind it. Go to System Settings > Privacy & Security, scroll down, and click "Open Anyway". This is needed only once.

**To update,** quit KineticWall in its menu in the menu bar, then drag the new version into Applications and choose "Replace". If you have connectors with a key, macOS asks once for your password, because the new version wants to read them. If you use the Lock Screen, the app asks once whether it may refresh it.

## Privacy

Without a connector, KineticWall makes no network request at all. With one, it contacts only the place that you connected. There are no accounts, no analytics and no update checks. Keys are in the keychain of your Mac and are only sent to the service that they belong to.

## Keyboard

| Keys | What they do |
|---|---|
| Arrow keys, Home, End | Move through the wallpapers |
| Return or Space | Open the highlighted wallpaper |
| Escape or ⌘[ | Go back |
| ⌘Return | Set the desktop |
| ⇧⌘Return | Set the Lock Screen |
| ⌥⌘Return | Set both |
| ⌘D | Add to or remove from the favorites |
| ⌘⌫ | Delete |
| ⌘P | Pause or resume |
| ⇧⌘N | Next wallpaper |
| ⌘O | Add videos |
| ⌘1 to ⌘7 | Switch between the pages |
| ⌥↑ and ⌥↓ | Move a wallpaper within a playlist |
| ← and → on a trim handle | Move it by one frame, with ⇧ by one second |

## Lock Screen

Under "My Screens", click "Set Up…", or choose "Set Lock Screen" for any wallpaper. The first time, the app leads you through the one step that macOS leaves to you: choosing "Current Wallpaper" under "KineticWall" in System Settings. After that, you change the Lock Screen in the app, whenever you like. Apple offers no official way to do this, so an update of macOS can break it. The wallpaper on the desktop would not be affected. [How it works](docs/LOCK-SCREEN.md)

## Where your things are

| Place | Contents |
|---|---|
| `~/Library/Application Support/KineticWall` | Your library: a copy of each video, and the database |
| `~/Library/Caches/KineticWall` | Small pictures and answers of services, made again when needed |
| Keychain, entry "KineticWall connectors" | The keys of your connectors |

**To remove KineticWall:** if you used it on the Lock Screen, click "Restore Original" in the settings first, and remove your connectors. Then quit it, and move the app and the two folders to the Trash.

## Build it yourself

You need Xcode 27. A developer account is not needed.

```bash
./Scripts/make-dmg.sh
```

This builds the app and puts a DMG into the folder `dist`. To work on the app, open `KineticWall.xcodeproj` in Xcode. [How to contribute](CONTRIBUTING.md)

| Document | Contents |
|---|---|
| [Connectors](docs/CONNECTORS.md) | Setting them up, the format for your own API, and adding another service |
| [Lock Screen](docs/LOCK-SCREEN.md) | How it works, and what to do when something is wrong |
| [Status](docs/STATUS.md) | What is done, known issues, decisions |
| [Roadmap](docs/ROADMAP.md) | All tasks and the manual checks |
| [Findings](docs/FINDINGS.md) | Measurements and facts, with how they were checked |
| [Concepts](docs/CONCEPTS.md) | Swift and Mac concepts, explained for web developers |
| [Brief](docs/BRIEF.md) | The original specification |

## Credits and license

KineticWall is available under the [MIT License](LICENSE).

The Lock Screen support builds on what [Phosphene](https://github.com/kageroumado/phosphene) and [Aerial](https://github.com/AerialScreensaver/Aerial) found out. Their notices are in the app, under Settings > Acknowledgements.

KineticWall is not affiliated with NASA, Pixabay or any other service that it can connect, and they don't endorse it. Videos belong to their creators. Check the terms of the service before you use one for more than your own desktop.

# Contributing

Bug reports, ideas and changes are welcome. For something larger, please open an issue first, so that nobody works in vain.

## Reporting a problem

Say what you did, what you expected and what happened, with your version of macOS and your Mac. The app writes down why it does something. These lines often explain a problem:

```bash
/usr/bin/log show --last 10m --info --predicate 'process BEGINSWITH "KineticWall" && category IN {"engine", "library", "playlists", "connectors", "lockscreen"}'
```

Please look through them before you post them. Names of your files are hidden by macOS, but better check.

## Building and testing

You need Xcode 27 and a Mac with Apple silicon.

**Give every build of your own another identifier.** Each build registers its Lock Screen extension with macOS, which may then start that copy instead of the one that you use every day. This runs all tests and keeps them apart from your installed app, its library and its settings:

```bash
xcodebuild test -project KineticWall.xcodeproj -scheme KineticWall -destination 'platform=macOS' -derivedDataPath /tmp/kineticwall APP_IDENTIFIER=test.kineticwall.trial "LOCK_SCREEN_FOLDER=Library/Application Support/KineticWall Trial/LockScreen"
```

If `xcodebuild` says that it needs Xcode, run this first:

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

A debug build can use a library of its own: add `-libraryFolder /tmp/trial` to the arguments of the scheme.

## Rules

[CLAUDE.md](CLAUDE.md) has the complete list, with the reasons. The most important ones:

- No third-party dependencies, no analytics, no accounts.
- Only connectors use the network, and only through `Web`.
- No force unwraps outside tests. Problems are shown to the user in words that help.
- New behavior comes with a test. Tests never use the internet, the real library or the real settings.
- Everything works with the keyboard and VoiceOver, too.
- Artwork, scenes and texts are your own, and you agree to the [MIT License](LICENSE).

## Good places to start

- **Another connector:** [docs/CONNECTORS.md](docs/CONNECTORS.md#adding-another-service) explains it step by step.
- **Another scene:** a shader as text in `KineticWall/Renderers/Scenes` and an entry in `WallpaperScene`.
- **Translations:** all texts can be translated, but there is only English so far.
- **Known issues:** see [docs/STATUS.md](docs/STATUS.md#known-issues).

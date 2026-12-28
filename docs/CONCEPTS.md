# Swift and Mac concepts used so far

Short explanations for a web developer. New concepts are added in the phase where they first appear.

| Concept | In web terms | Example here |
|---|---|---|
| `struct` and `class` | A struct is copied when passed on. A class is shared, like a JavaScript object | `Display` is a struct, `WallpaperEngine` a class |
| `protocol` | An interface | `WallpaperRenderer`: video now, Metal scenes in Phase 6 |
| `enum` with values | A TypeScript union type | `VideoFile.Problem` |
| Optional (`URL?`), `guard let` | A nullable type the compiler forces you to check | `video` in `DisplaySurface` |
| `async`, `await`, `Task` | As in JavaScript, but a `Task` can be cancelled | Loading a video in `DisplaySurface` |
| Main actor | The browser's main thread: all interface work happens there. In this app it is the default, and slow work must opt out with `@concurrent` | `VideoFile.loop(of:)` |
| ARC and `weak` | There is no garbage collector. An object is freed when its last reference goes, so two objects holding each other are never freed. `weak` breaks that circle | `[weak self]` in closures |
| `@Observable` | Vue's `reactive()`: a view redraws when a value it reads changes | `WallpaperEngine` |
| `@Environment` | React context or Laravel's container: a parent provides, any child receives | The engine in `MenuBarMenu` |
| App delegate | A service provider's `boot()`: hooks for launch, reopening and quitting | `AppDelegate` |
| `NotificationCenter` | An event bus | Display, sleep and wake events in `DisplayMonitor` |
| `NSWindow` and its level | A window with a `z-index` shared by all apps | `WallpaperWindow` sits between the system wallpaper and the icons |
| Space | One of the desktops in Mission Control. A window belongs to one unless told otherwise | `collectionBehavior` in `WallpaperWindow` |
| `NSView` and its layer | A DOM element and the surface the graphics chip draws | `PlayerView` |

## Added in Phase 2

| Concept | In web terms | Example here |
|---|---|---|
| Pure function | A function without side effects, easy to test with a table | `PlaybackPolicy.playback` |
| `didSet` | A watcher on a property, like Vue's `watch` | `batteryBehavior` in `WallpaperEngine` |
| `UserDefaults` | `localStorage` for apps | The battery setting |
| `@Bindable` | Two-way binding, `v-model` | The picker in `SettingsView` |
| Composition | A video timeline that refers to files without copying them | `VideoFile.loop(of:)` repeats a clip |
| `withLock`, `Mutex` | JavaScript never needs this: threads really run at the same time, so shared data must be locked | `WindowRecorder` in the tests |
| C callback with a pointer | An old C interface can't hold a Swift object, so it gets a raw address and we convert it back | `PowerSource` |

## Added in Phase 3

| Concept | In web terms | Example here |
|---|---|---|
| SwiftData, `@Model` | Eloquent: a class whose objects are rows in a database | `Wallpaper` |
| `ModelContainer`, `ModelContext` | The database connection, and the unit of work that collects changes until `save()` | `Library` |
| `@Query` | An Eloquent query whose result updates the page by itself | `WallpaperGrid` |
| Schema version and migration plan | Laravel migrations | `LibrarySchemaV1` |
| `@State` | React's `useState`: memory that belongs to one view | `filter` in `WallpaperGrid` |
| `Binding` | A value and its setter in one, to hand to a child: `v-model` on a component | `TraitMenu` |
| `NavigationSplitView`, `NavigationStack` | A layout with a sidebar, and a router with history | `MainWindow` |
| `LazyVGrid` | A virtualized list: only what is visible exists | `WallpaperGrid` |
| `NSViewRepresentable` | A wrapper that turns a plain JavaScript widget into a component | `WallpaperPreview` |
| Task group | `Promise.all`, here with only three at a time | `Library.insert` |
| `actor` | An object that handles one caller at a time, so its data needs no lock | `Limiter` |
| `NSCache` | An in-memory cache that forgets when it is full | `Thumbnails` |
| Generic type | As in TypeScript: `PerDisplay<Value>` holds identifiers in one place and files in another | `PerDisplay` |
| Key path | A reference to a property itself: `\.title` instead of `item => item.title` | `TraitMenu` |
| Copy on the same disk | macOS shares the data until one of the copies changes, so it takes no extra space | `ImportedWallpaper.adding` |

## Added in Phase 4

| Concept | In web terms | Example here |
|---|---|---|
| Injected clock | Laravel's `Carbon::setTestNow()`, but passed in instead of global | `PlaylistPlayer.Clock` |
| Injected random source | `mt_srand()` with a fixed number, so that a test always gets the same order | `SeededRandom` in the tests |
| `inout` and `&` | A parameter passed by reference, like `&$value` in PHP | The random source in `PlaylistPlan.position` |
| `extension` | Adds functions to a type you don't own, like a macro in Laravel | `TimeZone.firstMoment(showing:)` |
| Lightweight migration | A migration that only adds a table, so nothing has to be converted | `LibrarySchemaV2` |
| `Task.sleep` with the continuous clock | A `setTimeout` that keeps counting while the computer sleeps | `PlaylistPlayer` |
| Animation by the system | A CSS transition: the code says where to go, the graphics chip does the steps | `DisplaySurface.fadeIn` |
| Callback property | An event with a single listener | `Library.didChange` |
| Sheet | A modal dialog attached to its window | `WallpaperPicker` |

## Added in Phase 5

| Concept | In web terms | Example here |
|---|---|---|
| `AVAssetReader` and `AVAssetWriter` | Two streams: one takes pictures out of a file, the other puts them into a new one | `VideoExport.write` |
| Hardware encoder | A part of the chip made only for compressing video. The processor would take many times longer | `VideoExport.settings` |
| Video composition | Drawing instructions for each span of time, like CSS keyframes that are painted into a video | `EditedVideo` |
| `CMTime` | A time as a fraction, for example 1001/30000 s. Decimal numbers would add up to the wrong frame | `VideoEdit.Timing` |
| Cancelling a task | `AbortController`: the task is only asked to stop, and has to check for it | `Task.checkCancellation()` in `VideoExport` |
| Waiting before working | `debounce()`: each change cancels the one that is still waiting | `EditPreview.show` |
| `@GestureState` | State that exists only during a gesture and then resets by itself, even if the gesture is interrupted | `CropFrame` |
| Continuation | `new Promise((resolve, reject) => …)`: turns an old callback into something to `await` | `EditPreview.still(at:)` |
| `lazy var` | A value that is made on first use | `VideoEditor.preview` |
| What a closure captures | As in JavaScript, a function keeps what it uses alive. Without a garbage collector, that decides when memory is freed | `TraitPicker` |
| Metadata | Like the EXIF data of a photo: title, author and own entries inside the file | `WallpaperMetadata` |

## Added in Phase 6

| Concept | In web terms | Example here |
|---|---|---|
| Shader | A small program that runs on the graphics chip for thousands of pixels at the same time, as in WebGL | `DriftScene.shader` |
| Vertex and fragment function | The first one places the corners of a shape, the second one colors each pixel inside | `streak` and `water` in `RainScene` |
| Copies of a shape (instancing) | One command draws the same shape hundreds of times. Each copy knows its number and works out its own place | The drops in `RainScene` |
| Display link | `requestAnimationFrame`, with a rate that you choose | `SceneRenderer` |
| Pure function of time | An animation without memory: the same second always gives the same picture, like a CSS animation with a negative delay | `SceneMoment` |
| Chance from a number | `crc32($id)` as a random number: the same drop always gets the same place | `chance` in `SceneShader` |
| `SIMD2<Float>` | A pair of numbers that lies in memory exactly as the graphics chip expects it | `SceneMoment` |
| Smoothing over time | Each frame goes part of the way to the goal. The share depends on the time passed, not on the number of frames | `ScenePointer` |
| Premultiplied alpha | The color already contains its opacity. Light can then be added without covering anything | `SceneGraphics.compile` |
| `IOSurface` | Memory that the app, the graphics chip and the window system share without copying | `SceneGraphics.surface` |
| `Result` | A value or an error, kept for later, like a settled promise | `scene` in `SceneRenderer` |

## Added in Phase 7

| Concept | In web terms | Example here |
|---|---|---|
| App extension | A webhook handler: a small program of its own inside the app, which macOS starts when it needs an answer | `LockScreenExtension` |
| Target | One project can build several programs from partly the same files, like several entry points in Vite | `KineticWall` and `KineticWallLockScreen` |
| Build setting | A value from `.env` that is filled into configuration files | `$(LOCK_SCREEN_FOLDER)` in the extension's `Info.plist` |
| XPC | Remote procedure calls (like JSON-RPC) between two programs on the same Mac | `WallpaperHandler` answers `WallpaperAgent` |
| Darwin notification | Redis pub/sub with an empty message: "something has changed, go and look" | `LockScreenSignal` |
| Provider behind a protocol | A Laravel contract with a driver. The driver can be exchanged without touching the rest | `LockScreenProvider` and `WallpaperExtension` |
| Private framework | An internal API without documentation or promises. It can change with any update | `WallpaperExtensionKit` |
| Sandbox | A container with its own folder. Everything outside needs a permission | The extension may read only one folder of yours |
| Entitlement | A permission written into the signature of a program, like the scopes of an access token | The folder permission in `LockScreenExtension.entitlements` |
| Code signature | Ad hoc: a checksum without a name. With an Apple Account: a certificate that says who built it | Today's builds are signed ad hoc |
| Reflection | PHP's `ReflectionClass`: reading an object's properties by their names, because its type is unknown | `WallpaperInterface.value` |
| Selector | The name of a method as a value, as in `$object->$name()` | `keepOutOfItsOwnPlane` in `LockScreenSurface` |
| Archive | `serialize()` and `unserialize()`. Here Apple's class reads what we wrote | `PrivateObject` |
| Stream that keeps only the newest value | A debounced input: whoever is slow only sees the latest state, not every step | `wish` in `LockScreenPlayer` |
| Sample buffer | One frame of a video, compressed or not, together with the time at which it is due | `LoopingVideo.next` |
| Timebase | `currentTime` and `playbackRate` of a `<video>`, as an object of its own that can be stopped | `clock` in `LockScreenPlayer` |
| Atomic write | Write a new file next to the old one, then rename it. Nobody ever reads half a file | `LockScreenFolder.write` |
| `Process` | `proc_open()`: starts another program | `WallpaperExtension.restartService` |
| Notarization | Apple scans a finished app, so that other Macs open it without a warning. Needs a paid account | Not used, see the README |

## Added in Phase 9

| Concept | In web terms | Example here |
|---|---|---|
| Focus | `document.activeElement`: the one element that gets the key presses | `hasFocus` in `SelectableGrid` |
| Focused value | An event that bubbles up to the menu bar: "this is what the user is dealing with" | `\.wallpaper` in `SelectionCommands` |
| Captured value | A closure keeps the values from the moment it was made, like a stale closure in React | `Place` in `SelectableGrid` |
| Accessibility element | An ARIA role with `aria-label` and `aria-valuetext` | `WallpaperTile` |
| Sheet | A `<dialog>` that belongs to one window | `WelcomeView` |
| Reduce Motion | `prefers-reduced-motion` | `avoidsMotion` in `WallpaperEngine` |
| Icon Composer document | An SVG in layers. macOS adds light, shadow and the dark version | `AppIcon.icon` |
| Bundle identifier | The package name in `composer.json`: settings and permissions belong to it | `APP_IDENTIFIER` |
| Decoding time and showing time | A video stores its frames in another order than you see them, so each has two times | `placed` in `LoopingVideo` |

## Added in version 1.0

| Concept | In web terms | Example here |
|---|---|---|
| `URLSession` | `fetch`, with a configuration for cookies and cache. The `ephemeral` one is like a private window | `Web` |
| Keychain | A vault for secrets, like Laravel's encrypted environment file, but per user and guarded by macOS | `Keychain` |
| App Transport Security | The browser's rule against mixed content: `http://` is blocked unless it is in the own network | `WebProblem.notSecure` |
| Request signature | Like a signed URL or a webhook signature in Laravel: a checksum made with the secret, instead of the secret itself | `S3Signature` |
| Presigned address | `Storage::temporaryUrl()`: whoever has it can load one file for a while | `S3Signature.signed` |
| Resume data | What a download manager notes to go on with an HTTP range | `rest` in `Downloads` |
| Generic type (`SelectableGrid<Item, Tile>`) | A TypeScript generic: the same grid for wallpapers in the library and on the internet | `SelectableGrid` |
| `@concurrent` in a protocol | An interface that says: this runs in a worker, not on the main thread | `Connector` |
| Dispatch source | `fs.watch()`: macOS calls back when a folder changes | `FolderWatcher` |
| Popover and overlay | A `<div popover>` tied to a button, and a layer above the page | `InfoButton` and `TourView` |
| Even-odd rule | SVG's `fill-rule="evenodd"`: a shape inside a shape becomes a hole | `Spotlight` in `TourView` |
| Disk image (DMG) | A zip file that opens like a USB stick | `make-dmg.sh` |
| Gatekeeper | The browser's warning about an unknown download, for apps | "Open Anyway" in the README |
| App translocation | macOS runs a downloaded app from a random place until the user has moved it | `AppInfo.isOnDiskImage` |
| Derived value | `computed` in Vue: as long as nobody sets the Lock Screen, it is derived from the desktop | `lockScreenWallpaper(on:)` in `Desktop` |
| Symbols, stripping | Source maps inside the bundle: they help with crash reports, but they also show your folders. Stripping removes them | `Scripts/make-dmg.sh` |
| Backing scale factor | `devicePixelRatio`: how many pixels one point has | `Scripts/pictures/interface.swift` |

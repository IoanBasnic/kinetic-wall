import SwiftUI
import UniformTypeIdentifiers

/// Turns a video of the user into a wallpaper.
struct CreatorPage: View {
    @Environment(Navigation.self) private var navigation
    @Environment(Library.self) private var library
    @Environment(WallpaperEngine.self) private var engine
    @State private var isChoosing = false

    var body: some View {
        Group {
            if let editor = navigation.editor {
                EditorView(editor: editor).id(ObjectIdentifier(editor))
            } else {
                ContentUnavailableView {
                    Label("Make a Wallpaper", systemImage: Page.creator.symbol)
                } description: {
                    Text("Choose a video or drop one here. Then cut out the best part and find a smooth loop.")
                } actions: {
                    Button("Choose Video…") { isChoosing = true }
                }
            }
        }
        .navigationTitle(Page.creator.title)
        .toolbar {
            if let editor = navigation.editor {
                Button("Choose Another Video…", systemImage: "film") { isChoosing = true }
                    .disabled(editor.progress != nil)
                Button("Save to Library") { Task { await navigation.saveEdit(to: library) } }
                    .keyboardShortcut("s")
                    .buttonStyle(.borderedProminent)
                    .disabled(editor.progress != nil)
            }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.mpeg4Movie, .quickTimeMovie]) { result in
            // Failure here only means that no file was chosen.
            if case .success(let file) = result { Task { await navigation.edit(file, for: engine.displays.first) } }
        }
    }
}

private struct EditorView: View {
    let editor: VideoEditor
    /// SwiftUI can make this page twice. The preview, which both then share, has to tell them apart.
    @State private var page = UUID()

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 16) {
                CropView(editor: editor).frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 10) {
                    PlayButton(preview: editor.preview)
                    TrimBar(editor: editor)
                }
            }
            .padding(20)
            Divider()
            EditorForm(editor: editor).frame(width: 300)
        }
        .disabled(editor.progress != nil)
        .onAppear { editor.preview.appear(on: page, with: editor.edit) }
        .onChange(of: editor.edit) { editor.preview.show(editor.edit) }
        .onDisappear { editor.preview.disappear(from: page) }
        .task { await editor.preview.loadFilmstrip() }
    }
}

private struct PlayButton: View {
    let preview: EditPreview

    var body: some View {
        Button(preview.isPlaying ? "Pause" : "Play", systemImage: preview.isPlaying ? "pause.fill" : "play.fill", action: preview.togglePlayback)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(.title2)
            // Both symbols take up the same space, so that nothing moves.
            .frame(width: 24)
            .help(preview.isPlaying ? "Pause" : "Play")
    }
}

/// Everything about the wallpaper that can be set with a menu, a slider or the keyboard.
private struct EditorForm: View {
    @Bindable var editor: VideoEditor
    @Environment(WallpaperEngine.self) private var engine

    var body: some View {
        Form {
            Section {
                edge("Start", .start, editor.edit.start)
                edge("Loop point", .end, editor.edit.end)
                HStack {
                    Button("Find Loop Point") { Task { await editor.findLoopPoint() } }
                        .disabled(editor.loopSearch == .running || editor.edit.crossfade > 0)
                    Button("Show Loop", action: editor.preview.showLoop)
                    if editor.loopSearch == .running { ProgressView().controlSize(.small) }
                }
            } footer: {
                Text(loopHint)
            }
            Section {
                Picker("Speed", selection: Binding(
                    get: { editor.edit.speed }, set: { editor.edit.setSpeed($0, total: editor.details.duration) }
                )) {
                    ForEach(VideoEdit.speeds, id: \.self) { Text("\($0, format: .number)×") }
                }
                slider("Crossfade", value: $editor.edit.crossfade, in: 0...VideoEdit.longestCrossfade, step: 0.25) {
                    editor.edit.crossfade == 0 ? Text("Off") : Text("\(editor.edit.usableCrossfade, format: .number.precision(.fractionLength(0...2))) s")
                }
            }
            Section {
                Picker("Shape", selection: Binding(
                    get: { editor.edit.aspectRatio }, set: { editor.edit.setShape($0, in: editor.size) }
                )) {
                    ForEach(shapes, id: \.ratio) { Text($0.name).tag($0.ratio) }
                }
                let largestZoom = editor.edit.largestZoom(of: editor.size)
                if largestZoom > 1 {
                    slider("Zoom", value: $editor.edit.zoom, in: 1...largestZoom) {
                        Text("\(editor.edit.zoom, format: .number.precision(.fractionLength(1)))×")
                    }
                }
                Picker("Largest size", selection: $editor.edit.limit) {
                    ForEach(VideoEdit.SizeLimit.allCases, id: \.self) { Text($0.title) }
                }
            }
            Section {
                TextField("Title", text: $editor.title)
                TextField("Creator", text: $editor.creator, prompt: Text("Unknown"))
                TraitPicker(name: "Style", none: "None", options: WallpaperStyle.allCases, title: \.title, selection: $editor.style)
                TraitPicker(name: "Mood", none: "None", options: Mood.allCases, title: \.title, selection: $editor.mood)
                ThumbnailChooser(editor: editor)
            } footer: {
                Text(editor.resultText)
            }
        }
        .formStyle(.grouped)
    }

    /// Moves by single frames. For longer ways there are the handles below the picture.
    private func edge(_ name: LocalizedStringKey, _ edge: VideoEditor.Edge, _ time: Double) -> some View {
        func step(_ frames: Int) {
            editor.move(edge, byFrames: frames)
            editor.preview.glance(at: editor.frameTime(at: edge))
        }
        return LabeledContent(name) {
            Text(preciseTimeText(time)).monospacedDigit()
            Stepper { Text(name) } onIncrement: { step(1) } onDecrement: { step(-1) }
                .labelsHidden()
                .accessibilityValue(preciseTimeText(time))
        }
    }

    private func slider(
        _ name: LocalizedStringKey, value: Binding<Double>, in range: ClosedRange<Double>, step: Double? = nil,
        text: () -> Text
    ) -> some View {
        LabeledContent {
            Group {
                if let step { Slider(value: value, in: range, step: step) { Text(name) } } else { Slider(value: value, in: range) { Text(name) } }
            }
            .labelsHidden()
        } label: {
            Text(name)
            text().monospacedDigit()
        }
    }

    private var loopHint: LocalizedStringKey {
        if editor.edit.crossfade > 0 { return "The end fades into the beginning, so any loop point will do." }
        return switch editor.loopSearch {
        case nil, .running: "Looks for the moment around the loop point where the picture is most like the first one."
        case .seamless: "Here the loop can’t be seen."
        case .leastNoticeable: "Nothing nearby fits perfectly. This is the closest. A crossfade hides the jump."
        case .tooShort: "The video is too short to look for a loop."
        }
    }

    /// The displays come first, because most wallpapers are made for one of them.
    private var shapes: [(name: String, ratio: Double?)] {
        var shapes: [(name: String, ratio: Double?)] = [(String(localized: "Original"), nil)]
        let displays = engine.displays.map { ($0.name, $0.shape) }
        for (name, ratio) in displays + [("16:9", 16.0 / 9), ("16:10", 16.0 / 10), ("21:9", 64.0 / 27)] where !shapes.contains(where: { $0.ratio == ratio }) {
            shapes.append((name, ratio))
        }
        if !shapes.contains(where: { $0.ratio == editor.edit.aspectRatio }) {
            shapes.append((String(localized: "Another display"), editor.edit.aspectRatio))
        }
        return shapes
    }
}

/// The picture that stands for the wallpaper in the library.
private struct ThumbnailChooser: View {
    let editor: VideoEditor
    @State private var picture: CGImage?

    var body: some View {
        let edit = editor.edit, time = editor.thumbnailMoment
        LabeledContent("Thumbnail") {
            VStack(alignment: .trailing, spacing: 8) {
                Color.secondary.opacity(0.2)
                    .overlay {
                        if let picture { Image(decorative: picture, scale: 2).resizable().scaledToFill() }
                    }
                    .frame(width: 128, height: 72)
                    .clipShape(.rect(cornerRadius: 6))
                Button("Use Current Picture") { editor.thumbnailTime = editor.preview.time }
                if editor.thumbnailTime != nil {
                    Button("Choose Automatically") { editor.thumbnailTime = nil }
                }
            }
        }
        .task(id: Request(edit: edit, time: time)) {
            // While something is being moved, only its last position matters.
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil,
                  let new = await editor.preview.picture(of: edit, at: time), !Task.isCancelled else { return }
            picture = new
        }
    }

    private struct Request: Equatable {
        let edit: VideoEdit
        let time: Double
    }
}

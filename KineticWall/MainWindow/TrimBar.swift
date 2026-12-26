import SwiftUI

/// The original from beginning to end, with the part that is used between two handles.
struct TrimBar: View {
    let editor: VideoEditor
    /// The start when the gesture began.
    @State private var beginning: Double?
    @GestureState private var isMoving = false
    private static let handleWidth = 12.0
    private static let space = NamedCoordinateSpace.named("TrimBar")

    var body: some View {
        GeometryReader { geometry in
            // The handles need room at both ends.
            let width = geometry.size.width - 2 * Self.handleWidth, height = geometry.size.height
            let scale = width / editor.details.duration
            let start = Self.handleWidth + editor.edit.start * scale, end = Self.handleWidth + editor.edit.end * scale
            ZStack(alignment: .topLeading) {
                Filmstrip(images: editor.preview.filmstrip)
                    .frame(width: width, height: height)
                    .overlay(alignment: .topLeading) {
                        Shade(
                            frame: CGRect(x: start - Self.handleWidth, y: 0, width: end - start, height: height),
                            size: CGSize(width: width, height: height)
                        )
                    }
                    .clipShape(.rect(cornerRadius: 4))
                    .offset(x: Self.handleWidth)
                Color.clear
                    .contentShape(.rect)
                    .frame(width: max(end - start, 0), height: height)
                    .border(.tint, width: 3)
                    .offset(x: start)
                    .gesture(jump(scale: scale))
                    .gesture(moveBoth(scale: scale), isEnabled: editor.edit.end - editor.edit.start < editor.details.duration)
                Playhead(editor: editor, scale: scale).offset(x: Self.handleWidth)
                TrimHandle(editor: editor, edge: .start, scale: scale)
                    .frame(width: Self.handleWidth, height: height)
                    .offset(x: start - Self.handleWidth)
                TrimHandle(editor: editor, edge: .end, scale: scale)
                    .frame(width: Self.handleWidth, height: height)
                    .offset(x: end)
            }
            .coordinateSpace(Self.space)
        }
        .frame(height: 48)
        .onChange(of: isMoving) {
            guard !isMoving else { return }
            beginning = nil
            editor.preview.showOriginal(at: nil)
        }
        // With VoiceOver and the keyboard, the fields next to the picture do the same.
        .accessibilityHidden(true)
    }

    private func jump(scale: Double) -> some Gesture {
        SpatialTapGesture(coordinateSpace: Self.space).onEnded { tap in
            let time = (tap.location.x - Self.handleWidth) / scale
            editor.preview.jump(to: (time - editor.edit.start) / editor.edit.speed)
        }
    }

    /// Moves the start and the loop point together.
    private func moveBoth(scale: Double) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: Self.space)
            .updating($isMoving) { _, isMoving, _ in isMoving = true }
            .onChanged { drag in
                let start = beginning ?? editor.edit.start
                if beginning == nil { beginning = start }
                editor.moveBoth(toStart: start + drag.translation.width / scale)
                editor.preview.showOriginal(at: editor.frameTime(at: .start))
            }
    }
}

/// Moves the start or the loop point, and shows the frame there. The arrow keys move it by one frame, and with
/// the Shift key by one second.
private struct TrimHandle: View {
    let editor: VideoEditor
    let edge: VideoEditor.Edge
    /// Points per second.
    let scale: Double
    @State private var beginning: Double?
    @GestureState private var isMoving = false

    var body: some View {
        UnevenRoundedRectangle(cornerRadii: edge == .start ? .init(topLeading: 5, bottomLeading: 5) : .init(bottomTrailing: 5, topTrailing: 5))
            .fill(.tint)
            .overlay { Capsule().fill(.white).frame(width: 2, height: 16) }
            .contentShape(.rect)
            .focusable(interactions: .edit)
            .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
                let frames = press.modifiers.contains(.shift) ? Int(editor.details.frameRate.rounded()) : 1
                editor.move(edge, byFrames: press.key == .leftArrow ? -frames : frames)
                editor.preview.glance(at: editor.frameTime(at: edge))
                return .handled
            }
            .pointerStyle(.columnResize)
            .gesture(
                // Measured on the screen, because the handle itself moves.
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($isMoving) { _, isMoving, _ in isMoving = true }
                    .onChanged { drag in
                        let time = beginning ?? (edge == .start ? editor.edit.start : editor.edit.end)
                        if beginning == nil { beginning = time }
                        editor.move(edge, to: time + drag.translation.width / scale)
                        editor.preview.showOriginal(at: editor.frameTime(at: edge))
                    }
            )
            // Also happens if macOS interrupts the gesture.
            .onChange(of: isMoving) {
                guard !isMoving else { return }
                beginning = nil
                editor.preview.showOriginal(at: nil)
            }
    }
}

/// Reads the time itself. Otherwise the whole bar would be drawn again 15 times a second.
private struct Playhead: View {
    let editor: VideoEditor
    let scale: Double

    var body: some View {
        Capsule()
            .fill(.white)
            .shadow(radius: 1)
            .frame(width: 3)
            .offset(x: (editor.edit.start + editor.preview.time * editor.edit.speed) * scale - 1.5)
            .allowsHitTesting(false)
    }
}

private struct Filmstrip: View {
    let images: [CGImage]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(images.indices, id: \.self) { index in
                Color.clear
                    .overlay { Image(decorative: images[index], scale: 2).resizable().scaledToFill() }
                    .clipped()
            }
        }
        .background(.quaternary)
    }
}

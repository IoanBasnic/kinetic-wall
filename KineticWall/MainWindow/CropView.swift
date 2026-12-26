import SwiftUI

/// The whole picture of the original, with a frame around the part that becomes the wallpaper.
struct CropView: View {
    let editor: VideoEditor

    var body: some View {
        PreviewPlayer(preview: editor.preview)
            .overlay { CropFrame(editor: editor) }
            .aspectRatio(editor.size.width / editor.size.height, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 8))
    }
}

private struct PreviewPlayer: NSViewRepresentable {
    let preview: EditPreview

    /// The view belongs to the preview and outlives this one, so it only moves in here.
    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        preview.view.frame = container.bounds
        preview.view.autoresizingMask = [.width, .height]
        container.addSubview(preview.view)
        return container
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// Can be dragged with the pointer, moved with the arrow keys and enlarged with two fingers.
private struct CropFrame: View {
    let editor: VideoEditor
    /// The edit as it would be if the gesture ended now. The editor only learns about the result, because
    /// each change there updates the whole page.
    @GestureState private var moving: VideoEdit?
    private static let keyStep = 0.01

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size, scale = size.width / editor.size.width
            let crop = (moving ?? editor.edit).crop(of: editor.size), isCropped = crop.size != editor.size
            let frame = crop.applying(CGAffineTransform(scaleX: scale, y: scale))
            ZStack(alignment: .topLeading) {
                Color.clear
                if isCropped {
                    Shade(frame: frame, size: size)
                    Rectangle().strokeBorder(.white, lineWidth: 2)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
            .contentShape(.rect)
            .pointerStyle(isCropped ? (moving == nil ? .grabIdle : .grabActive) : nil)
            .gesture(drag(in: size))
            .simultaneousGesture(magnify)
        }
        .focusable(interactions: .edit)
        .onMoveCommand { direction in
            switch direction {
            case .left: move(by: CGSize(width: -Self.keyStep, height: 0))
            case .right: move(by: CGSize(width: Self.keyStep, height: 0))
            case .up: move(by: CGSize(width: 0, height: -Self.keyStep))
            case .down: move(by: CGSize(width: 0, height: Self.keyStep))
            @unknown default: break
            }
        }
        .onKeyPress(.space) {
            editor.preview.togglePlayback()
            return .handled
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("Part of the picture")
        .accessibilityValue(position)
        .accessibilityAction(named: "Move Left") { move(by: CGSize(width: -0.05, height: 0)) }
        .accessibilityAction(named: "Move Right") { move(by: CGSize(width: 0.05, height: 0)) }
        .accessibilityAction(named: "Move Up") { move(by: CGSize(width: 0, height: -0.05)) }
        .accessibilityAction(named: "Move Down") { move(by: CGSize(width: 0, height: 0.05)) }
    }

    private var position: Text {
        let crop = editor.edit.crop(of: editor.size)
        let x = crop.midX / editor.size.width, y = crop.midY / editor.size.height
        return Text("\(x, format: .percent.precision(.fractionLength(0))) from the left, \(y, format: .percent.precision(.fractionLength(0))) from the top")
    }

    private func move(by offset: CGSize) { editor.edit.move(by: offset, in: editor.size) }

    private func drag(in size: CGSize) -> some Gesture {
        func moved(_ drag: DragGesture.Value) -> VideoEdit {
            var edit = editor.edit
            edit.move(by: CGSize(width: drag.translation.width / size.width, height: drag.translation.height / size.height), in: editor.size)
            return edit
        }
        return DragGesture(minimumDistance: 1)
            .updating($moving) { drag, moving, _ in moving = moved(drag) }
            .onEnded { editor.edit = moved($0) }
    }

    private var magnify: some Gesture {
        func zoomed(_ gesture: MagnifyGesture.Value) -> VideoEdit {
            var edit = editor.edit
            edit.zoom = min(max(edit.zoom * gesture.magnification, 1), edit.largestZoom(of: editor.size))
            return edit
        }
        return MagnifyGesture()
            .updating($moving) { gesture, moving, _ in moving = zoomed(gesture) }
            .onEnded { editor.edit = zoomed($0) }
    }
}

/// Darkens everything around a frame. Four plain rectangles only have to be moved. One shape with a hole
/// would have to be drawn again each time.
struct Shade: View {
    let frame: CGRect
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            part(CGRect(x: 0, y: 0, width: size.width, height: frame.minY))
            part(CGRect(x: 0, y: frame.maxY, width: size.width, height: size.height - frame.maxY))
            part(CGRect(x: 0, y: frame.minY, width: frame.minX, height: frame.height))
            part(CGRect(x: frame.maxX, y: frame.minY, width: size.width - frame.maxX, height: frame.height))
        }
        .allowsHitTesting(false)
    }

    private func part(_ area: CGRect) -> some View {
        Color.black.opacity(0.6)
            .frame(width: max(area.width, 0), height: max(area.height, 0))
            .offset(x: area.minX, y: area.minY)
    }
}

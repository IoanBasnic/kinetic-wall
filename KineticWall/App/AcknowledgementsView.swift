import SwiftUI

/// Names the projects whose work this app builds on.
struct AcknowledgementsView: View {
    @Environment(\.dismiss) private var dismiss

    /// The project, its address and its copyright notice.
    static let projects = [
        ("Phosphene", "github.com/kageroumado/phosphene", "Copyright (c) 2026 kageroumado"),
        ("Aerial", "github.com/AerialScreensaver/Aerial", "Copyright (c) 2015–present Guillaume Louel, and contributors"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Acknowledgements").font(.title2.bold())
            Text("""
                How a wallpaper reaches the Lock Screen was found out by these projects. \(AppInfo.name) follows their \
                findings with code of its own.
                """)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Self.projects, id: \.0) { name, address, notice in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).bold()
                            Text(verbatim: address).foregroundStyle(.secondary)
                            Text(verbatim: notice)
                        }
                    }
                    Text(verbatim: Self.license).font(.caption)
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .fixedSize(horizontal: false, vertical: false)
        .padding(20)
        .frame(width: 460, height: 420)
    }

    /// The same for both. It has to be shown as it is, so it is not translated.
    static let license = """
        MIT License

        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated \
        documentation files (the "Software"), to deal in the Software without restriction, including without limitation \
        the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and \
        to permit persons to whom the Software is furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial portions of \
        the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO \
        THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF \
        CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS \
        IN THE SOFTWARE.
        """
}

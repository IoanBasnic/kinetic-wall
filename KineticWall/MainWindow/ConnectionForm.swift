import SwiftUI

/// Asks for what a connector needs, and tries it before it is saved.
struct ConnectionForm: View {
    enum Subject: Identifiable {
        case new(Service.Kind)
        case existing(Connection)

        var id: String {
            switch self {
            case .new(let kind): "\(kind)"
            case .existing(let connection): connection.id.uuidString
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(Connections.self) private var connections
    @Environment(Navigation.self) private var navigation
    @State private var name: String
    @State private var storage = S3Settings()
    @State private var api = CatalogSettings()
    /// What the user types. A key that is already in the keychain is never shown.
    @State private var key = ""
    @State private var removesKey = false
    /// Whether the names of the fields are open. They need so much room that the form has to scroll.
    @State private var showsNames = false
    @State private var test: Task<Void, Never>?
    @State private var problem: String?
    /// How it is saved now. Nil for a new one.
    private let existing: Connection?
    private let kind: Service.Kind

    init(subject: Subject) {
        switch subject {
        case .new(let kind):
            existing = nil
            self.kind = kind
        case .existing(let connection):
            existing = connection
            kind = connection.service.kind
        }
        _name = State(initialValue: existing?.name ?? "")
        switch existing?.service {
        case .s3(let settings): _storage = State(initialValue: settings)
        case .catalog(let settings):
            _api = State(initialValue: settings)
            _showsNames = State(initialValue: settings.fields != CatalogSettings.Fields())
        case .nasa, .pixabay, nil: break
        }
    }

    private var service: Service {
        switch kind {
        case .nasa: .nasa
        case .pixabay: .pixabay
        case .s3: .s3(storage)
        case .catalog: .catalog(api)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ServiceSymbol(kind: kind)
                VStack(alignment: .leading, spacing: 2) {
                    Text(existing.map { "Edit “\($0.name)”" } ?? (kind == .catalog ? "Connect a Web API" : "Connect \(kind.title)")).font(.title3.bold())
                    Text(kind.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding([.horizontal, .top], 20)
            Form {
                switch kind {
                case .nasa: EmptyView()
                case .pixabay: PixabayFields(key: keyField("Key"))
                case .s3: S3Fields(name: $name, settings: $storage, key: keyField("Secret key"))
                case .catalog: CatalogFields(name: $name, settings: $api, showsNames: $showsNames, key: keyField("Key"))
                }
            }
            .formStyle(.grouped)
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 4)
            }
            HStack {
                if test != nil {
                    ProgressView().controlSize(.small)
                    Text("Trying it out…").foregroundStyle(.secondary)
                } else if problem != nil {
                    // The internet may simply be away at the moment.
                    Button("Save Anyway") { save(checksFirst: false) }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Connect" : "Save") { save(checksFirst: true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isComplete || test != nil)
            }
            .padding(20)
        }
        .frame(width: 520, height: showsNames ? 660 : nil)
        .fixedSize(horizontal: false, vertical: !showsNames)
        .onDisappear { test?.cancel() }
        .onChange(of: service, startOver)
        .onChange(of: key, startOver)
    }

    private func keyField(_ title: LocalizedStringKey) -> KeyField {
        KeyField(title: title, key: $key, removesKey: $removesKey, isStored: existing?.hasKey == true)
    }

    private var isComplete: Bool {
        switch kind {
        case .nasa: true
        case .pixabay: existing?.hasKey == true && !removesKey || !newKey.isEmpty
        case .s3: !storage.bucket.allSatisfy(\.isWhitespace)
        case .catalog: CatalogConnector.url(api.address) != nil
        }
    }

    /// What was tried is no longer what is in the form. It stays editable all the time, or it would lose the keyboard.
    private func startOver() {
        test?.cancel()
        test = nil
        problem = nil
    }

    private var newKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save(checksFirst: Bool) {
        let name = name.trimmingCharacters(in: .whitespaces)
        var connection = existing ?? Connection(name: "", service: service)
        connection.service = service
        connection.name = name.isEmpty ? service.place ?? kind.title : name
        // Nil keeps the one in the keychain.
        let key = !newKey.isEmpty ? newKey : removesKey || existing == nil ? "" : nil
        problem = nil
        test = Task {
            do {
                if checksFirst {
                    _ = try await connections.connector(for: connection, key: key).wallpapers(matching: "", page: nil)
                }
                try Task.checkCancellation()
                try await connections.save(connection, key: key)
                dismiss()
                if existing == nil { navigation.path = [.connection(connection.id)] }
                test = nil
            } catch {
                // After a change, there may be another test already.
                guard !Task.isCancelled else { return }
                problem = error.localizedDescription
                test = nil
            }
        }
    }
}

/// Takes a new key. One that is stored is only mentioned.
private struct KeyField: View {
    let title: LocalizedStringKey
    @Binding var key: String
    @Binding var removesKey: Bool
    let isStored: Bool

    var body: some View {
        SecureField(title, text: $key, prompt: isStored && !removesKey ? Text("In your keychain") : Text("Paste it here"))
        if isStored { Toggle("Remove the stored key", isOn: $removesKey).disabled(!key.isEmpty) }
    }
}

private struct PixabayFields: View {
    let key: KeyField

    var body: some View {
        Section {
            key
            if let page = URL(string: "https://pixabay.com/api/docs/#api_search_images") {
                Link("Get your free key on pixabay.com…", destination: page)
            }
        } footer: {
            Text("After signing in, the page shows your key in green, next to “key (required)”. It stays in the keychain of your Mac.")
        }
    }
}

private struct S3Fields: View {
    @Binding var name: String
    @Binding var settings: S3Settings
    let key: KeyField

    var body: some View {
        Section {
            TextField("Name", text: $name, prompt: Text("My videos"))
            TextField("Bucket", text: $settings.bucket, prompt: Text(verbatim: "my-wallpapers"))
            TextField("Folder", text: $settings.folder, prompt: Text("The whole bucket"))
            TextField("Region", text: $settings.region, prompt: Text(verbatim: "us-east-1"))
            TextField("Address", text: $settings.endpoint, prompt: Text("Amazon"))
        } footer: {
            Text("""
                Leave the address empty for Amazon. Other providers show theirs in their settings, for example \
                “https://….r2.cloudflarestorage.com” with the region “auto”.
                """)
        }
        Section {
            TextField("Access key", text: $settings.keyID, prompt: Text("None, for a public bucket"))
            key
        } footer: {
            Text("A key that may only read this one bucket is enough, and safest. The secret key stays in the keychain of your Mac and is never sent.")
        }
    }
}

private struct CatalogFields: View {
    @Binding var name: String
    @Binding var settings: CatalogSettings
    @Binding var showsNames: Bool
    let key: KeyField

    var body: some View {
        Section {
            TextField("Name", text: $name, prompt: Text("My API"))
            TextField("Address", text: $settings.address, prompt: Text(verbatim: "https://example.com/wallpapers.json"))
        } footer: {
            Text("If the API can search or has pages, write {search} and {page} where it expects them.")
        }
        Section {
            key
            TextField("Header", text: $settings.header, prompt: Text(verbatim: "Authorization: Bearer"))
        } footer: {
            Text("Leave the header empty unless the API wants its own, such as “X-Api-Key”. If the key belongs into the address, write {key} there.")
        }
        Section {
            DisclosureGroup("Names of the Fields", isExpanded: $showsNames) {
                TextField("List", text: $settings.fields.list)
                TextField("Video", text: $settings.fields.video)
                TextField("Title", text: $settings.fields.title)
                TextField("Creator", text: $settings.fields.creator)
                TextField("Description", text: $settings.fields.about)
                TextField("Picture", text: $settings.fields.picture)
                TextField("Website", text: $settings.fields.page)
                TextField("Next page", text: $settings.fields.next)
            }
        } footer: {
            if showsNames { Text("What the API calls them. Use dots to go deeper, for example “data.items” or “files.0.url”.") }
        }
    }
}

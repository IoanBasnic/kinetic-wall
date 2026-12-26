import SwiftUI

/// The user's connectors, and what else can be connected.
struct ConnectorsPage: View {
    @Environment(Connections.self) private var connections
    @Environment(Navigation.self) private var navigation
    @State private var form: ConnectionForm.Subject?

    var body: some View {
        List {
            if !connections.all.isEmpty {
                Section("Your Connectors") {
                    ForEach(connections.all) { connection in
                        NavigationLink(value: Destination.connection(connection.id)) { ConnectionRow(connection: connection) }
                            .contextMenu {
                                if connection.service.kind != .nasa { Button("Edit…", systemImage: "pencil") { form = .existing(connection) } }
                                Button("Remove…", systemImage: "trash", role: .destructive) { navigation.itemToDelete = .connection(connection.id) }
                            }
                    }
                }
            }
            Section("Add a Connector") {
                ForEach(connections.available) { kind in
                    ServiceRow(kind: kind) { add(kind) }
                }
                Text("""
                    A connector looks into another place for wallpapers. What you pick is downloaded once and then stays in your \
                    library, so it works without the internet. \(AppInfo.name) contacts only the places that you connect here.
                    """)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
                .listRowSeparator(.hidden)
            }
        }
        .navigationTitle(Page.connectors.title)
        .sheet(item: $form) { ConnectionForm(subject: $0) }
    }

    private func add(_ kind: Service.Kind) {
        guard kind == .nasa else { return form = .new(kind) }
        // Nothing has to be filled in.
        let connection = Connection(name: kind.title, service: .nasa)
        Task {
            try? await connections.save(connection, key: nil)
            navigation.path = [.connection(connection.id)]
        }
    }
}

private struct ConnectionRow: View {
    let connection: Connection

    var body: some View {
        HStack(spacing: 14) {
            ServiceSymbol(kind: connection.service.kind)
            VStack(alignment: .leading, spacing: 3) {
                Text(connection.name).font(.headline)
                Text(details).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private var details: String {
        guard let place = connection.service.place else { return connection.service.kind.summary }
        return "\(connection.service.kind.title) · \(place)"
    }
}

private struct ServiceRow: View {
    let kind: Service.Kind
    let connect: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            ServiceSymbol(kind: kind)
            VStack(alignment: .leading, spacing: 3) {
                Text(kind.title).font(.headline)
                Text(kind.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(kind == .nasa ? "Connect" : "Connect…", action: connect)
                .accessibilityLabel("Connect \(kind.title)")
        }
        .padding(.vertical, 6)
    }
}

struct ServiceSymbol: View {
    let kind: Service.Kind

    var body: some View {
        Image(systemName: kind.symbol)
            .font(.title3)
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(color.gradient, in: .rect(cornerRadius: 10))
            .accessibilityHidden(true)
    }

    private var color: Color {
        switch kind {
        case .nasa: .indigo
        case .pixabay: .green
        case .s3: .orange
        case .catalog: .blue
        }
    }
}

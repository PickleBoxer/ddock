import AppKit
import SwiftUI

/// Database drill-down, pushed from `ProjectDetailView`'s Database row.
struct DatabaseDetailView: View {
    let db: DDEVDatabaseInfo
    let approot: String
    let ddevService: DDEVService

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    RowIcon(systemImage: "cylinder.fill", tint: .orange, size: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Database")
                            .font(.title2)
                            .bold()
                        Text("\(DatabaseClientLauncher.displayName(for: db.databaseType)) \(db.databaseVersion)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, Theme.Spacing.sm)

                DatabaseLauncherButtons(databaseType: db.databaseType, approot: approot, ddevService: ddevService)
            }

            Section {
                copyableRow(label: "Host", value: "\(db.host):\(db.port)")
                copyableRow(label: "Username", value: db.username)
                copyableRow(label: "Password", value: db.password)
                copyableRow(label: "Database", value: db.databaseName)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Database")
    }

    /// Value in a monospaced "code" style, plus a copy button - faster than select-then-⌘C for
    /// pasting into a database client.
    private func copyableRow(label: String, value: String) -> some View {
        LabeledContent(label) {
            HStack(spacing: 6) {
                Text(value)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                Button {
                    copyToClipboard(value)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.plain)
                .help("Copy \(label)")
            }
        }
    }

    private func copyToClipboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}

#Preview {
    NavigationStack {
        DatabaseDetailView(
            db: DDEVDatabaseInfo(
                databaseType: "mysql",
                databaseVersion: "8.0",
                host: "db",
                port: "3306",
                publishedPort: 32770,
                username: "db",
                password: "db",
                databaseName: "db"
            ),
            approot: "/Users/preview/myproject",
            ddevService: DDEVService(pathResolver: .ddev())
        )
    }
}

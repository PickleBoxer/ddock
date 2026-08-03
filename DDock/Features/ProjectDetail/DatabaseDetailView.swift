import SwiftUI

/// Database drill-down, pushed from `ProjectDetailView`'s Database row.
struct DatabaseDetailView: View {
    let db: DDEVDatabaseInfo
    let approot: String

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    RowIcon(systemImage: "cylinder.fill", tint: .orange, size: 60)
                    Text("Database")
                        .font(.title2)
                        .bold()
                    Text("\(DatabaseClientLauncher.displayName(for: db.databaseType)) \(db.databaseVersion)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Spacing.sm)
            }

            Section {
                LabeledContent("Host", value: "\(db.host):\(db.port)")
                LabeledContent("Username", value: db.username)
                LabeledContent("Password", value: db.password)
                LabeledContent("Database", value: db.databaseName)
            }
            // Credentials are meant to be copied into a database client.
            .textSelection(.enabled)

            Section("Quick Connect") {
                DatabaseLauncherButtons(databaseType: db.databaseType, approot: approot)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Database")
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
            approot: "/Users/preview/myproject"
        )
    }
}

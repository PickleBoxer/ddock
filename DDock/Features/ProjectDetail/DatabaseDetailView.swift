import AppKit
import SwiftUI

/// A pushed `NavigationStack` destination, not a standalone window. Gets its own internal
/// category sub-navigation (mirroring System Settings.app's own sidebar-to-detail pattern) rather
/// than one long scrolling page, per ticket 08's decision (`.scratch/database-management`).
struct DatabaseDetailView: View {
    let db: DDEVDatabaseInfo
    let projectName: String
    let approot: String
    let store: any ProjectLifecycleControlling & DatabaseManaging
    @Environment(\.dismiss) private var dismiss

    @State private var category: DatabaseCategory? = .connection
    @State private var compression: DDEV.ExportCompression = .gzip
    @State private var pendingAction: DatabaseDestructiveAction?

    var body: some View {
        NavigationSplitView {
            List(selection: $category) {
                DatabaseIdentityRow(db: db)
                ForEach(DatabaseCategory.allCases.filter { $0 != .connection }) { cat in
                    Text(cat.rawValue)
                        .tag(cat)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 150, ideal: 170)
        } detail: {
            VStack(spacing: 0) {
                Form {
                    categoryContent
                }
                .formStyle(.grouped)

                Divider()
                footer
            }
            .navigationTitle((category ?? .connection).rawValue)
        }
        .navigationTitle("Database")
        .navigationSubtitle(projectName)
        .task(id: projectName) {
            await store.fetchSnapshots(for: projectName)
        }
        .operationErrorAlert(store.databaseOperationTracker)
        .confirmationDialog(
            title,
            isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }),
            titleVisibility: .visible,
            presenting: pendingAction
        ) { action in
            confirmationButtons(for: action)
        } message: { action in
            Text(message(for: action))
        }
    }

    /// Quick-connect actions (CLI + whichever GUI clients are installed) live here, always visible
    /// regardless of which sidebar category is selected - not tucked inside the Connection page.
    /// Back sits opposite them, since this is a pushed `NavigationStack` destination, not a window.
    private var footer: some View {
        HStack {
            DatabaseLauncherButtons(databaseType: db.databaseType, approot: approot, store: store)
            Spacer()
            Button("Back", systemImage: "chevron.left") { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.lg)
    }

    @ViewBuilder
    private var categoryContent: some View {
        switch category ?? .connection {
        case .connection:
            Section {
                DatabaseConnectionSection(db: db)
            }
        case .snapshots:
            Section {
                DatabaseSnapshotsSection(projectName: projectName, store: store, pendingAction: $pendingAction)
            }
        case .importExport:
            Section("Export") {
                DatabaseExportSection(projectName: projectName, store: store, compression: $compression)
            }
            Section("Import") {
                DatabaseImportSection(projectName: projectName, pendingAction: $pendingAction)
            }
        case .diagnostics:
            Section {
                DatabaseDiagnosticsSection(projectName: projectName, approot: approot, store: store)
            }
        }
    }

    // MARK: - Destructive confirmation

    private var title: String {
        switch pendingAction {
        case .restore: "Restore Snapshot"
        case .deleteSnapshot: "Delete Snapshot"
        case .importDatabase: "Import Database"
        case .importFiles: "Import Files"
        case nil: ""
        }
    }

    @ViewBuilder
    private func confirmationButtons(for action: DatabaseDestructiveAction) -> some View {
        switch action {
        case .restore(let snapshot):
            Button("Create Snapshot First") {
                pendingAction = nil
                Task { await createSnapshotThenRestore(snapshot) }
            }
            Button("Restore", role: .destructive) {
                pendingAction = nil
                Task { await store.restoreSnapshot(for: projectName, approot: approot, name: snapshot.name) }
            }
            Button("Cancel", role: .cancel) { pendingAction = nil }
        case .deleteSnapshot(let snapshot):
            Button("Delete", role: .destructive) {
                pendingAction = nil
                Task { await store.deleteSnapshot(for: projectName, name: snapshot.name) }
            }
            Button("Cancel", role: .cancel) { pendingAction = nil }
        case .importDatabase(let source):
            Button("Create Snapshot First") {
                pendingAction = nil
                Task { await createSnapshotThenImportDatabase(source) }
            }
            Button("Import", role: .destructive) {
                pendingAction = nil
                Task { await store.importDatabase(for: projectName, from: source) }
            }
            Button("Cancel", role: .cancel) { pendingAction = nil }
        case .importFiles(let source):
            Button("Import", role: .destructive) {
                pendingAction = nil
                Task { await store.importFiles(for: projectName, approot: approot, from: source) }
            }
            Button("Cancel", role: .cancel) { pendingAction = nil }
        }
    }

    private func message(for action: DatabaseDestructiveAction) -> String {
        switch action {
        case .restore(let snapshot):
            "Restoring “\(snapshot.name)” will overwrite the live database with this snapshot's contents. This cannot be undone.\n\nMost recent snapshot: \(recentSnapshotDescription)."
        case .deleteSnapshot(let snapshot):
            "Deleting “\(snapshot.name)” cannot be undone."
        case .importDatabase(let source):
            "Importing “\(source.lastPathComponent)” will overwrite the “\(db.databaseName)” database with the selected file's contents. This cannot be undone.\n\nMost recent snapshot: \(recentSnapshotDescription)."
        case .importFiles(let source):
            "Importing “\(source.lastPathComponent)” will replace the contents of the project's upload directory. This cannot be undone."
        }
    }

    private var recentSnapshotDescription: String {
        guard let mostRecent = store.snapshots(for: projectName).max(by: { $0.created < $1.created }) else {
            return "No existing snapshot for this project"
        }
        return mostRecent.created.formatted(.relative(presentation: .named))
    }

    /// Per ticket 04's decision: on success, auto-proceed to the original action rather than
    /// requiring a second explicit confirmation; on failure, abort without touching the live
    /// database and let the snapshot-creation error surface instead.
    private func createSnapshotThenRestore(_ snapshot: DDEVSnapshot) async {
        await store.createSnapshot(for: projectName, name: nil)
        guard store.databaseOperationTracker.error(for: DatabaseOperationID(projectID: projectName, kind: .createSnapshot)) == nil else { return }
        await store.restoreSnapshot(for: projectName, approot: approot, name: snapshot.name)
    }

    private func createSnapshotThenImportDatabase(_ source: URL) async {
        await store.createSnapshot(for: projectName, name: nil)
        guard store.databaseOperationTracker.error(for: DatabaseOperationID(projectID: projectName, kind: .createSnapshot)) == nil else { return }
        await store.importDatabase(for: projectName, from: source)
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
            projectName: "preview-project",
            approot: "/Users/preview/myproject",
            store: ProjectStore(ddev: Container().ddev, shareProviderAvailability: Container().shareProviderAvailability)
        )
    }
}

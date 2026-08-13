import AppKit
import SwiftUI

private enum DatabaseCategory: String, CaseIterable, Identifiable, Hashable {
    case connection = "Connection"
    case snapshots = "Snapshots"
    case importExport = "Import & Export"
    case diagnostics = "Diagnostics"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .connection: "key.fill"
        case .snapshots: "clock.arrow.circlepath"
        case .importExport: "arrow.up.arrow.down"
        case .diagnostics: "stethoscope"
        }
    }
}

private enum DatabaseDestructiveAction {
    case restore(DDEVSnapshot)
    case deleteSnapshot(DDEVSnapshot)
    case importDatabase(source: URL)
    case importFiles(source: URL)
}

/// A pushed `NavigationStack` destination, not a standalone window. Gets its own internal
/// category sub-navigation (mirroring System Settings.app's own sidebar-to-detail pattern) rather
/// than one long scrolling page, per ticket 08's decision (`.scratch/database-management`).
struct DatabaseDetailView: View {
    let db: DDEVDatabaseInfo
    let projectName: String
    let approot: String
    let store: any ProjectLifecycleControlling & DatabaseManaging

    @State private var category: DatabaseCategory? = .connection
    @State private var compression: DDEV.ExportCompression = .gzip
    @State private var pendingAction: DatabaseDestructiveAction?

    var body: some View {
        NavigationSplitView {
            List(selection: $category) {
                identityRow
                ForEach(DatabaseCategory.allCases.filter { $0 != .connection }) { cat in
                    Label(cat.rawValue, systemImage: cat.systemImage)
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
    private var footer: some View {
        HStack {
            DatabaseLauncherButtons(databaseType: db.databaseType, approot: approot, store: store)
            Spacer()
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.lg)
    }

    @ViewBuilder
    private var categoryContent: some View {
        switch category ?? .connection {
        case .connection:
            Section {
                copyableRow(label: "Host", value: "\(db.host):\(db.port)")
                copyableRow(label: "Username", value: db.username)
                copyableRow(label: "Password", value: db.password)
                copyableRow(label: "Database", value: db.databaseName)
            }
        case .snapshots:
            Section {
                snapshotsContent
            }
        case .importExport:
            Section("Export") {
                exportContent
            }
            Section("Import") {
                importContent
            }
        case .diagnostics:
            Section {
                diagnosticsContent
            }
        }
    }

    /// A real List row, not a custom-styled header - shares the exact same insets, corner
    /// radius, and selection material every other sidebar row gets for free, mirroring how
    /// System Settings' network identity card is itself a selectable row, not separate chrome.
    private var identityRow: some View {
        HStack(alignment: .center, spacing: 10) {
            TintedIcon(systemImage: "cylinder.fill", tint: .orange, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Database")
                    .font(.headline)
                Text("\(DatabaseClientLauncher.displayName(for: db.databaseType)) \(db.databaseVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .tag(DatabaseCategory.connection)
    }

    /// Plain selectable text, no copy button - matching System Settings' own read-only value rows
    /// (e.g. an IP address field), which rely on text selection rather than an explicit affordance.
    private func copyableRow(label: String, value: String) -> some View {
        LabeledContent(label) {
            Text(value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
        }
    }

    // MARK: - Snapshots

    @ViewBuilder
    private var snapshotsContent: some View {
        if store.isLoadingSnapshots(for: projectName) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading snapshots…").foregroundStyle(.secondary)
            }
        } else if let error = store.snapshotsError(for: projectName) {
            VStack(alignment: .leading, spacing: 6) {
                Text(error.localizedDescription).foregroundStyle(.secondary)
                Button("Retry") {
                    Task { await store.fetchSnapshots(for: projectName) }
                }
            }
        } else {
            let snapshots = store.snapshots(for: projectName).sorted(by: { $0.created > $1.created })
            if snapshots.isEmpty {
                Text("No snapshots yet.").foregroundStyle(.secondary)
            } else {
                ForEach(snapshots) { snapshot in
                    snapshotRow(snapshot)
                }
            }
        }

        Button {
            Task { await store.createSnapshot(for: projectName, name: nil) }
        } label: {
            if store.databaseOperationTracker.isPending(DatabaseOperationID(projectID: projectName, kind: .createSnapshot)) {
                ProgressView().controlSize(.small)
            } else {
                Label("Create Snapshot", systemImage: "plus.circle")
            }
        }
    }

    private func snapshotRow(_ snapshot: DDEVSnapshot) -> some View {
        let isRestoring = store.databaseOperationTracker.isPending(DatabaseOperationID(projectID: projectName, kind: .restoreSnapshot(snapshot.name)))
        let isDeleting = store.databaseOperationTracker.isPending(DatabaseOperationID(projectID: projectName, kind: .deleteSnapshot(snapshot.name)))
        return LabeledContent {
            HStack(spacing: 8) {
                if isRestoring || isDeleting {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Restore") { pendingAction = .restore(snapshot) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(role: .destructive) { pendingAction = .deleteSnapshot(snapshot) } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.name)
                Text(snapshot.created, format: .relative(presentation: .named))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        // No swipe actions on macOS (per ticket 02's research) - context menu + inline buttons instead.
        .contextMenu {
            Button("Restore") { pendingAction = .restore(snapshot) }
            Button("Delete", role: .destructive) { pendingAction = .deleteSnapshot(snapshot) }
        }
    }

    // MARK: - Export / Import

    private var exportContent: some View {
        Group {
            Picker("Compression", selection: $compression) {
                ForEach(DDEV.ExportCompression.allCases, id: \.self) { format in
                    Text(exportCompressionLabel(format)).tag(format)
                }
            }
            .pickerStyle(.segmented)

            Button {
                presentExportPanel()
            } label: {
                if store.databaseOperationTracker.isPending(DatabaseOperationID(projectID: projectName, kind: .exportDatabase)) {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Export Database…", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    private var importContent: some View {
        Group {
            actionRow(
                title: "Import Database",
                description: "Replace the live database with a SQL dump.",
                buttonLabel: "Import…",
                isPending: false,
                action: presentImportDatabasePanel
            )
            actionRow(
                title: "Import Files",
                description: "Replace the project's upload directory.",
                buttonLabel: "Import…",
                isPending: false,
                action: presentImportFilesPanel
            )
        }
    }

    /// Label-and-description on the left, a single action button on the right - matching System
    /// Settings' own row style (e.g. "DHCP lease" / "Renew DHCP Lease").
    private func actionRow(title: String, description: String, buttonLabel: String, isPending: Bool, action: @escaping () -> Void) -> some View {
        LabeledContent {
            if isPending {
                ProgressView().controlSize(.small)
            } else {
                Button(buttonLabel, action: action)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(description)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func exportCompressionLabel(_ format: DDEV.ExportCompression) -> String {
        switch format {
        case .gzip: "Gzip"
        case .bzip2: "Bzip2"
        case .xz: "XZ"
        case .none: "None"
        }
    }

    private func presentExportPanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = exportFilename
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await store.exportDatabase(for: projectName, to: url, compression: compression) }
    }

    private var exportFilename: String {
        let ext: String
        switch compression {
        case .gzip: ext = "sql.gz"
        case .bzip2: ext = "sql.bz2"
        case .xz: ext = "sql.xz"
        case .none: ext = "sql"
        }
        let date = Date.now.formatted(.iso8601.year().month().day())
        return "\(projectName)-\(date).\(ext)"
    }

    private func presentImportDatabasePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pendingAction = .importDatabase(source: url)
    }

    /// One combined panel - `import-files --source` accepts either a directory or an archive file.
    private func presentImportFilesPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pendingAction = .importFiles(source: url)
    }

    // MARK: - Diagnostics

    private var diagnosticsContent: some View {
        Group {
            diagnosticRow(
                title: "Check DB Match",
                description: "Verify the database matches the project's configured type and version.",
                kind: .checkDatabaseMatch
            ) {
                Task { await store.checkDatabaseMatch(for: projectName, approot: approot) }
            }
            diagnosticRow(
                title: "Volume DB Version",
                description: "Read the database type and version found in the running container.",
                kind: .volumeDatabaseVersion
            ) {
                Task { await store.volumeDatabaseVersion(for: projectName, approot: approot) }
            }
        }
    }

    private func diagnosticRow(title: String, description: String, kind: DatabaseOperationID.Kind, action: @escaping () -> Void) -> some View {
        let opID = DatabaseOperationID(projectID: projectName, kind: kind)
        return VStack(alignment: .leading, spacing: 6) {
            actionRow(
                title: title,
                description: description,
                buttonLabel: "Check",
                isPending: store.databaseOperationTracker.isPending(opID),
                action: action
            )
            if let message = store.diagnosticsMessage(for: projectName, kind: kind) {
                Text(message)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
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
            store: ProjectStore(ddev: Container().ddev)
        )
    }
}

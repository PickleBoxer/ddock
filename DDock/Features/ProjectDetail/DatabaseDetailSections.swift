import AppKit
import SwiftUI

enum DatabaseCategory: String, CaseIterable, Identifiable, Hashable {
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

enum DatabaseDestructiveAction {
    case restore(DDEVSnapshot)
    case deleteSnapshot(DDEVSnapshot)
    case importDatabase(source: URL)
    case importFiles(source: URL)
}

/// A real `List` row, not a custom-styled header - shares the exact same insets, corner radius,
/// and selection material every other sidebar row gets for free, mirroring how System Settings'
/// network identity card is itself a selectable row, not separate chrome.
struct DatabaseIdentityRow: View {
    let db: DDEVDatabaseInfo

    var body: some View {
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
}

/// Plain selectable text, no copy button - matching System Settings' own read-only value rows
/// (e.g. an IP address field), which rely on text selection rather than an explicit affordance.
struct CopyableRow: View {
    let label: String
    let value: String

    var body: some View {
        LabeledContent(label) {
            Text(value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
        }
    }
}

struct DatabaseConnectionSection: View {
    let db: DDEVDatabaseInfo

    var body: some View {
        CopyableRow(label: "Host", value: "\(db.host):\(db.port)")
        CopyableRow(label: "Username", value: db.username)
        CopyableRow(label: "Password", value: db.password)
        CopyableRow(label: "Database", value: db.databaseName)
    }
}

struct DatabaseSnapshotsSection: View {
    let projectName: String
    let store: any DatabaseManaging
    @Binding var pendingAction: DatabaseDestructiveAction?

    var body: some View {
        Group {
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
                        SnapshotRow(projectName: projectName, snapshot: snapshot, store: store, pendingAction: $pendingAction)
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
    }
}

struct SnapshotRow: View {
    let projectName: String
    let snapshot: DDEVSnapshot
    let store: any DatabaseManaging
    @Binding var pendingAction: DatabaseDestructiveAction?

    var body: some View {
        let isRestoring = store.databaseOperationTracker.isPending(DatabaseOperationID(projectID: projectName, kind: .restoreSnapshot(snapshot.name)))
        let isDeleting = store.databaseOperationTracker.isPending(DatabaseOperationID(projectID: projectName, kind: .deleteSnapshot(snapshot.name)))
        LabeledContent {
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
}

struct DatabaseExportSection: View {
    let projectName: String
    let store: any DatabaseManaging
    @Binding var compression: DDEV.ExportCompression

    var body: some View {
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
}

struct DatabaseImportSection: View {
    let projectName: String
    @Binding var pendingAction: DatabaseDestructiveAction?

    var body: some View {
        LabeledActionRow(
            title: "Import Database",
            description: "Replace the live database with a SQL dump.",
            buttonLabel: "Import…",
            isPending: false,
            action: presentImportDatabasePanel
        )
        LabeledActionRow(
            title: "Import Files",
            description: "Replace the project's upload directory.",
            buttonLabel: "Import…",
            isPending: false,
            action: presentImportFilesPanel
        )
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
}

/// Label-and-description on the left, a single action button on the right - matching System
/// Settings' own row style (e.g. "DHCP lease" / "Renew DHCP Lease").
struct LabeledActionRow: View {
    let title: String
    let description: String
    let buttonLabel: String
    let isPending: Bool
    let action: () -> Void

    var body: some View {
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
}

struct DatabaseDiagnosticsSection: View {
    let projectName: String
    let approot: String
    let store: any DatabaseManaging

    var body: some View {
        DiagnosticRow(
            projectName: projectName,
            title: "Check DB Match",
            description: "Verify the database matches the project's configured type and version.",
            kind: .checkDatabaseMatch,
            store: store
        ) {
            Task { await store.checkDatabaseMatch(for: projectName, approot: approot) }
        }
        DiagnosticRow(
            projectName: projectName,
            title: "Volume DB Version",
            description: "Read the database type and version found in the running container.",
            kind: .volumeDatabaseVersion,
            store: store
        ) {
            Task { await store.volumeDatabaseVersion(for: projectName, approot: approot) }
        }
    }
}

struct DiagnosticRow: View {
    let projectName: String
    let title: String
    let description: String
    let kind: DatabaseOperationID.Kind
    let store: any DatabaseManaging
    let action: () -> Void

    var body: some View {
        let opID = DatabaseOperationID(projectID: projectName, kind: kind)
        VStack(alignment: .leading, spacing: 6) {
            LabeledActionRow(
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
}

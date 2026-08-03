import AppKit
import Foundation
import SwiftUI

/// Quick-connect buttons for a project's database - one CLI client (chosen by `databaseType`,
/// never both) plus a button per installed GUI client. Feature-scoped rather than `Core/` since
/// only `ProjectDetailView`'s Database section uses it - see
/// `docs/architecture.md#core-vs-features-boundary`.
///
/// Commands and gating confirmed against DDEV's own source
/// (`.scratch/project-detail-redesign/research/db-launcher-feasibility.md`): each GUI command is
/// itself gated by DDEV to a `DBTypes` set and a `HostBinaryExists` check, so DDock mirrors both
/// checks here rather than surfacing a raw `ddev` CLI error for an unsupported/missing app.
enum DatabaseClientLauncher {
    struct GUIApp: Identifiable, Sendable {
        let bundleIdentifier: String
        let name: String
        let systemImage: String
        /// `nil` means the app supports every database type DDEV does.
        let supportedDatabaseTypes: Set<String>?
        let ddevCommand: String

        var id: String { bundleIdentifier }
    }

    static let knownGUIApps: [GUIApp] = [
        GUIApp(
            bundleIdentifier: "com.sequel-ace.sequel-ace", name: "Sequel Ace", systemImage: "cylinder.split.1x2",
            supportedDatabaseTypes: ["mysql", "mariadb"], ddevCommand: "sequelace"
        ),
        GUIApp(
            bundleIdentifier: "com.tinyapp.TablePlus", name: "TablePlus", systemImage: "tablecells",
            supportedDatabaseTypes: nil, ddevCommand: "tableplus"
        ),
        GUIApp(
            bundleIdentifier: "com.araeliumgroup.querious", name: "Querious", systemImage: "magnifyingglass",
            supportedDatabaseTypes: ["mysql", "mariadb"], ddevCommand: "querious"
        ),
        GUIApp(
            bundleIdentifier: "org.jkiss.dbeaver.core.product", name: "DBeaver", systemImage: "server.rack",
            supportedDatabaseTypes: nil, ddevCommand: "dbeaver"
        )
    ]

    static func installedGUIApps(for databaseType: String) -> [GUIApp] {
        knownGUIApps.filter { app in
            (app.supportedDatabaseTypes?.contains(databaseType) ?? true)
                && NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) != nil
        }
    }

    /// `.capitalized` mangles these ("Mysql", "Postgres") - DDEV's own `database_type` values are
    /// lowercase, so a display mapping is needed the same way `DDEVStatus.displayName` has one.
    static func displayName(for databaseType: String) -> String {
        switch databaseType {
        case "mysql": "MySQL"
        case "mariadb": "MariaDB"
        case "postgres": "PostgreSQL"
        default: databaseType.capitalized
        }
    }

    /// `mysql`/`mariadb` -> `mysql`, `postgres` -> `psql`, matching DDEV's own `DBTypes` gating -
    /// any other/unknown type has no CLI client to offer.
    static func cliCommand(for databaseType: String) -> (label: String, ddevCommand: String)? {
        switch databaseType {
        case "mysql", "mariadb": ("mysql CLI", "mysql")
        case "postgres": ("psql CLI", "psql")
        default: nil
        }
    }

    /// Fire-and-forget for GUI apps - DDEV's own `sequelace`/`tableplus`/`querious`/`dbeaver`
    /// scripts hand off to `open` and return in well under a second regardless of the GUI app's
    /// own launch time (see the research file above), so there's nothing to await here.
    static func launchGUIApp(_ app: GUIApp, approot: String) {
        launch(app.ddevCommand, approot: approot)
    }

    /// `ddev mysql`/`ddev psql` are genuinely blocking, interactive foreground processes (attach a
    /// TTY, drop into a REPL) - not something to run headlessly from a button handler. Opening a
    /// terminal at the project root is the safe stand-in; auto-typing the command itself would
    /// need per-terminal-app scripting (Terminal/iTerm2/Ghostty/Warp all differ) that hasn't been
    /// researched, so it's left as a manual step for now.
    static func openCLITerminal(approot: String) throws(OpenInServiceError) {
        try OpenInService.openInTerminal(path: approot)
    }

    private static func launch(_ command: String, approot: String) {
        Task {
            let commonPaths = ["/opt/homebrew/bin/ddev", "/usr/local/bin/ddev", "/opt/local/bin/ddev"]
            guard let ddevPath = commonPaths.first(where: FileManager.default.fileExists) else { return }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: ddevPath)
            process.arguments = [command]
            process.currentDirectoryURL = URL(fileURLWithPath: approot, isDirectory: true)
            try? process.run()
        }
    }
}

/// The actual quick-connect buttons row - one CLI button (if the database type has one) plus a
/// button per installed GUI client. Self-contained with its own error alert so any call site can
/// just drop it in.
struct DatabaseLauncherButtons: View {
    let databaseType: String
    let approot: String
    @State private var openInError: OpenInServiceError?

    var body: some View {
        HStack(spacing: 8) {
            if let cli = DatabaseClientLauncher.cliCommand(for: databaseType) {
                Button {
                    openCLITerminal()
                } label: {
                    Label(cli.label, systemImage: "terminal")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            ForEach(DatabaseClientLauncher.installedGUIApps(for: databaseType)) { app in
                Button {
                    DatabaseClientLauncher.launchGUIApp(app, approot: approot)
                } label: {
                    Label(app.name, systemImage: app.systemImage)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .alert(
            "Couldn't Complete Action",
            isPresented: Binding(get: { openInError != nil }, set: { if !$0 { openInError = nil } }),
            presenting: openInError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
    }

    private func openCLITerminal() {
        do {
            try DatabaseClientLauncher.openCLITerminal(approot: approot)
        } catch {
            openInError = error
        }
    }
}

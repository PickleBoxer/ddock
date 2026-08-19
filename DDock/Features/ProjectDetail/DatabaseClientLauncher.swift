import AppKit
import Foundation
import SwiftUI

/// Quick-connect clients for a project's database. Mirrors DDEV's own database-type and
/// installed-app gating rather than surfacing a raw `ddev` error for an unsupported client.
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

    /// DDEV's `database_type` values are lowercase and `.capitalized` mangles them ("Mysql").
    static func displayName(for databaseType: String) -> String {
        switch databaseType {
        case "mysql": "MySQL"
        case "mariadb": "MariaDB"
        case "postgres": "PostgreSQL"
        default: databaseType.capitalized
        }
    }

    /// Matches DDEV's own `DBTypes` gating - any other type has no CLI client to offer.
    static func cliCommand(for databaseType: String) -> (label: String, ddevCommand: String)? {
        switch databaseType {
        case "mysql", "mariadb": ("mysql CLI", "mysql")
        case "postgres": ("psql CLI", "psql")
        default: nil
        }
    }

    /// Fire-and-forget: DDEV's client scripts hand off to `open` and return immediately, whatever
    /// the GUI app's own launch time.
    static func launchGUIApp(_ app: GUIApp, approot: String, store: any ProjectLifecycleControlling) {
        Task {
            await store.launchGUIClient(app.ddevCommand, at: approot)
        }
    }

    /// `ddev mysql`/`ddev psql` attach a TTY and block, so a terminal at the project root is the
    /// stand-in and typing the command stays manual.
    static func openCLITerminal(approot: String) async throws(LaunchError) {
        try await TerminalLauncher.open(path: approot)
    }
}

struct DatabaseLauncherButtons: View {
    let databaseType: String
    let approot: String
    let store: any ProjectLifecycleControlling
    @State private var openInError: LaunchError?

    var body: some View {
        HStack(spacing: 8) {
            if let cli = DatabaseClientLauncher.cliCommand(for: databaseType) {
                Button {
                    Task {
                        await $openInError.capturingError { () async throws(LaunchError) in
                            try await DatabaseClientLauncher.openCLITerminal(approot: approot)
                        }
                    }
                } label: {
                    Label(cli.label, systemImage: "terminal")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle)
            }

            ForEach(DatabaseClientLauncher.installedGUIApps(for: databaseType)) { app in
                Button {
                    DatabaseClientLauncher.launchGUIApp(app, approot: approot, store: store)
                } label: {
                    Label(app.name, systemImage: app.systemImage)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle)
            }
        }
        .openInErrorAlert($openInError)
    }
}

import SwiftUI

enum MaintenanceSettingsAction: String, CaseIterable, Identifiable {
    case poweroff, cleanAll, deleteImages

    var id: String { rawValue }

    var title: String {
        switch self {
        case .poweroff: "Poweroff"
        case .cleanAll: "Clean All"
        case .deleteImages: "Delete All Images"
        }
    }

    var searchID: String {
        switch self {
        case .poweroff: "maintenance.poweroff"
        case .cleanAll: "maintenance.cleanAll"
        case .deleteImages: "maintenance.deleteImages"
        }
    }

    var shortDescription: String {
        switch self {
        case .poweroff: "Stops all running projects and containers."
        case .cleanAll: "Removes stopped containers and unused images."
        case .deleteImages: "Deletes all DDEV Docker images."
        }
    }

    var shortButtonLabel: String {
        switch self {
        case .poweroff: "Stop"
        case .cleanAll: "Clean"
        case .deleteImages: "Delete"
        }
    }

    var message: String {
        switch self {
        case .poweroff: "This stops all running DDEV projects and their containers. Projects can be started again individually."
        case .cleanAll: "This removes all stopped DDEV containers and unused DDEV Docker images system-wide. This cannot be undone."
        case .deleteImages: "This deletes all DDEV-related Docker images. They'll be re-downloaded the next time a project starts. This cannot be undone."
        }
    }
}

/// Row style confirmed live against a "Current"/"Proposed" prototype comparison: title + short
/// description on the leading edge, a small red destructive button on the trailing edge - not the
/// earlier whole-row-is-a-button style.
struct MaintenanceSettingsSection: View {
    /// Derived, not hand-written - `MaintenanceSettingsAction` already owns `searchID`/`title`, so
    /// this can't drift the way the other sections' hand-written entries can. See
    /// `SettingsSearchIndex.swift`.
    static let searchEntries: [SettingsSearchEntry] = MaintenanceSettingsAction.allCases.map {
        .init(id: $0.searchID, label: $0.title, category: .maintenance)
    }

    let ddev: any MaintenanceExecuting
    /// System-wide half of ADR-0011 - shared with `ProjectStore`/`AddonStore`/`GlobalConfigState`
    /// via `Container`, so this is mutually exclusive with every project lock in both directions.
    let operationLock: ProjectOperationLock
    var highlightedID: String?

    @State private var pendingAction: MaintenanceSettingsAction?
    @State private var runningAction: MaintenanceSettingsAction?
    @State private var errorMessage: String?

    var body: some View {
        Section {
            ForEach(MaintenanceSettingsAction.allCases) { action in
                LabeledContent {
                    if runningAction == action {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button(action.shortButtonLabel, role: .destructive) {
                            pendingAction = action
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(.red)
                        .disabled(runningAction != nil)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(action.title)
                        Text(action.shortDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .id(action.searchID)
                .listRowBackground(searchHighlightBackground(action.searchID, highlightedID: highlightedID))
            }
        }
        .confirmationDialog(
            pendingAction?.title ?? "",
            isPresented: $pendingAction.isPresented(),
            titleVisibility: .visible,
            presenting: pendingAction
        ) { action in
            Button(action.title, role: .destructive) {
                pendingAction = nil
                Task { await perform(action) }
            }
            Button("Cancel", role: .cancel) { pendingAction = nil }
        } message: { action in
            Text(action.message)
        }

        if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.error)
        }
    }

    private func perform(_ action: MaintenanceSettingsAction) async {
        runningAction = action
        await operationLock.runSystemWide {
            () async throws(DDEVError) in
            switch action {
            case .poweroff: try await ddev.poweroff()
            case .cleanAll: try await ddev.cleanAll()
            case .deleteImages: try await ddev.deleteAllImages()
            }
        }
        errorMessage = operationLock.systemWideError?.localizedDescription
        runningAction = nil
    }
}

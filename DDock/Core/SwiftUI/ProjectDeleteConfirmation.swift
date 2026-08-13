import SwiftUI

extension View {
    /// Shared "Delete Project" confirmation - used by the list, the menu-bar panel, and Project
    /// Detail's own delete action. `ddev delete` snapshots the database by default, so this single
    /// gate is enough - no separate "create snapshot first" step like the database import/restore
    /// flows need.
    func deleteProjectConfirmation(_ pendingDeleteID: Binding<DDEVProject.ID?>, store: any ProjectMaintaining) -> some View {
        confirmationDialog(
            "Delete Project",
            isPresented: Binding(get: { pendingDeleteID.wrappedValue != nil }, set: { if !$0 { pendingDeleteID.wrappedValue = nil } }),
            presenting: pendingDeleteID.wrappedValue
        ) { id in
            Button("Delete", role: .destructive) {
                pendingDeleteID.wrappedValue = nil
                Task { await store.deleteProject(for: id) }
            }
            Button("Cancel", role: .cancel) { pendingDeleteID.wrappedValue = nil }
        } message: { id in
            Text("Deleting “\(id)” removes its containers and configuration. ddev creates a database snapshot first, so its data isn't permanently lost.")
        }
    }
}

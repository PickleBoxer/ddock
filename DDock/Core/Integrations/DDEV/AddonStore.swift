import Foundation
import Observation

/// One row in the Add-on Manager's list: a catalog entry joined against the current project's
/// installed set, or a synthetic row for an installed add-on with no catalog match (a
/// manually-installed add-on from the "Install from URL" sheet, whose `repository` is a raw URL
/// rather than `owner/repo`). Without the synthetic row, such an add-on would be invisible and
/// effectively unremovable through the UI.
struct AddonRow: Identifiable {
    let addon: DDEVAddon?
    let installed: DDEVInstalledAddon?

    var id: String { installed?.repository ?? addon?.id ?? "" }
    var title: String { addon?.title ?? installed?.name ?? "" }
    var isOfficial: Bool { addon?.type == .official }

    /// Passed to `get` for both a fresh install and an update - the installed manifest's own
    /// `repository` is authoritative when present (it matches the original source verbatim, so a
    /// manual URL/tarball install re-installs correctly), falling back to the catalog's
    /// `owner/repo` shorthand for a not-yet-installed row.
    var installSource: String { installed?.repository ?? addon?.id ?? "" }
}

/// Global add-on catalog + each project's installed set, and the fallible install/remove
/// operations. Kept separate from `ProjectStore` - the catalog is global (not per-project like
/// everything else `ProjectStore` holds) and this needs the cross-window `pendingSelection` slot,
/// which wouldn't fit `ProjectStore`'s existing shape.
@Observable
@MainActor
final class AddonStore {
    private let catalogLoadable = Loadable<[DDEVAddon]>(emptyValue: [])
    var catalog: [DDEVAddon] { catalogLoadable.value }
    var isLoadingCatalog: Bool { catalogLoadable.isLoading }
    var catalogError: DDEVError? { catalogLoadable.error }

    private let installedLoadables = KeyedLoadable<DDEVProjectRecord.ID, [DDEVInstalledAddon]>(emptyValue: [])
    /// Not `private` - `AddonManagerView` reads it directly to wire `.operationErrorAlert(_:)`,
    /// mirroring `ProjectStore.operationLock`.
    let operationLock: ProjectOperationLock

    /// Set by a launcher (e.g. Project Detail's "Add-ons" row) right before `openWindow(id:
    /// .addonManager)`. Consumed via `.onChange`, not `.onAppear`/`.task` - opening an
    /// already-open singleton `Window` only refocuses it without recreating the view, so a
    /// one-time hook would miss a second launcher click fired while the window's already open.
    var pendingSelection: DDEVProjectRecord.ID?

    private let ddev: any AddonExecuting

    init(ddev: any AddonExecuting, operationLock: ProjectOperationLock) {
        self.ddev = ddev
        self.operationLock = operationLock
    }

    func fetchCatalog() async {
        await catalogLoadable.fetch { [self] () async throws(DDEVError) in
            try await ddev.fetchAddonCatalog()
        }
    }

    /// Fetches the catalog only if this app session hasn't already requested it - the Add-on
    /// Manager's `.task` calls this instead of `fetchCatalog()` so reopening the window, or
    /// switching projects within it, doesn't refetch. The "Refresh" button bypasses this by
    /// calling `fetchCatalog()` directly.
    func fetchCatalogIfNeeded() async {
        guard !catalogLoadable.hasBeenRequested else { return }
        await fetchCatalog()
    }

    func installed(for id: DDEVProjectRecord.ID) -> [DDEVInstalledAddon] { installedLoadables.value(for: id) }
    func isLoadingInstalled(for id: DDEVProjectRecord.ID) -> Bool { installedLoadables.isLoading(for: id) }
    func installedError(for id: DDEVProjectRecord.ID) -> DDEVError? { installedLoadables.error(for: id) }

    func fetchInstalled(for id: DDEVProjectRecord.ID) async {
        await installedLoadables.fetch(for: id) { [self] () async throws(DDEVError) in
            try await ddev.fetchInstalledAddons(id)
        }
    }

    /// Installed add-ons sorted first (stable) - the view layers its own search filter on top.
    func rows(for id: DDEVProjectRecord.ID) -> [AddonRow] {
        var installedByRepository = Dictionary(uniqueKeysWithValues: installed(for: id).map { ($0.repository, $0) })

        var rows = catalog.map { addon in
            AddonRow(addon: addon, installed: installedByRepository.removeValue(forKey: addon.id))
        }
        // Whatever's left has no catalog match - a manually-installed, non-catalog add-on.
        rows += installedByRepository.values.map { AddonRow(addon: nil, installed: $0) }

        return rows.sorted { $0.installed != nil && $1.installed == nil }
    }

    /// Also the Update action when `source` names an already-installed row - `get` performs no
    /// diffing (confirmed live), so every call pays the full install cost regardless.
    func install(_ source: String, for id: DDEVProjectRecord.ID) async {
        await performAddonOperation(.installAddon(source), for: id) {
            () async throws(DDEVError) in try await self.ddev.installAddon(source, for: id)
        }
    }

    func remove(_ row: AddonRow, for id: DDEVProjectRecord.ID) async {
        guard let name = row.installed?.name else { return }
        await performAddonOperation(.removeAddon(row.installSource), for: id) {
            () async throws(DDEVError) in try await self.ddev.removeAddon(name, for: id)
        }
    }

    func isBusy(_ row: AddonRow, for id: DDEVProjectRecord.ID) -> Bool {
        switch operationLock.currentOperation(for: id) {
        case .installAddon(let source), .removeAddon(let source):
            source == row.installSource
        default:
            false
        }
    }

    private func performAddonOperation(
        _ operation: ProjectOperation, for id: DDEVProjectRecord.ID, action: () async throws(DDEVError) -> Void
    ) async {
        await operationLock.performAction(operation, for: id, action: action, refetch: {
            await self.fetchInstalled(for: id)
        })
    }
}

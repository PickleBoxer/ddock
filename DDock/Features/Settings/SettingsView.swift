import SwiftUI

/// Hosted in a plain `Window` (`App.swift`), not a `Settings` scene - the latter was confirmed live
/// to disable minimize/zoom and to push `.searchable` onto a full-width row instead of rendering it
/// inline with the title bar, on this OS. Sidebar `NavigationSplitView`, not a toolbar-tab
/// `TabView` - confirmed live against a 5-category prototype
/// (`.scratch/settings-redesign-v2/issues/04-sidebar-layout-decision.md`) that the sidebar holds up
/// at this category count, reversing an earlier 3-category toolbar-tab decision. `.searchable` sits
/// on the `NavigationSplitView` itself, not one column, so it covers the whole hierarchy.
struct SettingsView: View {
    let toolchain: Toolchain
    let ddev: DDEV
    let shareProviderAvailability: ShareProviderAvailability
    let operationLock: ProjectOperationLock
    let projectListing: any ProjectListing
    var onRunOnboarding: () -> Void

    @State private var category: SettingsCategory? = .general
    @State private var searchText = ""
    @State private var pendingScrollID: String?
    @State private var highlightedID: String?
    @State private var highlightResetTask: Task<Void, Never>?

    private var searchMatches: [SettingsSearchEntry] {
        guard !searchText.isEmpty else { return [] }
        return settingsSearchIndex.filter { $0.label.localizedStandardContains(searchText) }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            SettingsCategoryDetail(
                category: category ?? .general,
                toolchain: toolchain,
                ddev: ddev,
                shareProviderAvailability: shareProviderAvailability,
                operationLock: operationLock,
                projectListing: projectListing,
                onRunOnboarding: onRunOnboarding,
                pendingScrollID: $pendingScrollID,
                highlightedID: $highlightedID,
                highlightResetTask: $highlightResetTask
            )
        }
        // .toolbar: Apple's own "Adding a search interface to your app" doc shows this exact
        // NavigationSplitView + .searchable(placement: .toolbar) shape rendering the field
        // compactly in the toolbar's upper-right corner, inline with the title bar - not a
        // separate full-width row. The earlier full-width-row rendering traced back to the
        // Settings window being fixed-size/non-resizable (see App.swift), not to this placement.
        .searchable(text: $searchText, placement: .toolbar, prompt: "Search Settings")
        .searchSuggestions {
            ForEach(searchMatches) { entry in
                Button {
                    jump(to: entry)
                } label: {
                    Label(entry.label, systemImage: entry.category.symbolName)
                }
            }
        }
        .onSubmit(of: .search) {
            if let first = searchMatches.first { jump(to: first) }
        }
    }

    /// Split into two sections rather than one flat list: Global and Maintenance configure the
    /// underlying `ddev` CLI itself, not just this app, and grouping them under their own "DDEV"
    /// header makes that distinction obvious at a glance instead of reading like more DDock
    /// preferences alongside General/Editor & Terminal/Project Folders.
    private var sidebar: some View {
        List(selection: $category) {
            Section(SettingsCategoryGroup.ddock.rawValue) {
                ForEach(SettingsCategory.allCases.filter { $0.group == .ddock }) { category in
                    categoryRow(category)
                }
            }
            Section(SettingsCategoryGroup.ddev.rawValue) {
                ForEach(SettingsCategory.allCases.filter { $0.group == .ddev }) { category in
                    categoryRow(category)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 150, ideal: 170)
    }

    private func categoryRow(_ category: SettingsCategory) -> some View {
        Label {
            Text(category.title)
        } icon: {
            TintedIcon(systemImage: category.symbolName, tint: category.tint, size: 20)
        }
        .tag(category)
    }

    private func jump(to entry: SettingsSearchEntry) {
        searchText = ""
        pendingScrollID = entry.id
        category = entry.category
    }
}

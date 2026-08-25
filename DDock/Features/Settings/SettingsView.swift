import AppKit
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
    var onRunOnboarding: () -> Void

    @State private var category: SettingsCategory? = .general
    @State private var searchText = ""
    @State private var pendingScrollID: String?
    @State private var highlightedID: String?
    @State private var highlightResetTask: Task<Void, Never>?
    /// Hoisted here, not owned by `GlobalSettingsSection`/`ShareSettingsSection` - one shared
    /// Draft (ADR-0013) so switching between those two categories, or closing this window, can be
    /// gated on the same `isDirty` regardless of which category's fields were actually edited.
    @State private var globalConfigState: GlobalConfigState
    /// Staged destination for a category switch attempted while `globalConfigState.isDirty` -
    /// resolved by the "Unsaved Changes" `confirmationDialog` below.
    @State private var pendingCategory: SettingsCategory?
    /// Staged window reference for a close attempted while `globalConfigState.isDirty` - resolved
    /// by the same dialog, which calls `window.close()` directly once the user decides.
    @State private var pendingWindowClose: NSWindow?

    init(
        toolchain: Toolchain, ddev: DDEV, shareProviderAvailability: ShareProviderAvailability,
        operationLock: ProjectOperationLock, projectListing: any ProjectListing, onRunOnboarding: @escaping () -> Void
    ) {
        self.toolchain = toolchain
        self.ddev = ddev
        self.shareProviderAvailability = shareProviderAvailability
        self.onRunOnboarding = onRunOnboarding
        _globalConfigState = State(initialValue: GlobalConfigState(ddev: ddev, operationLock: operationLock, projectListing: projectListing))
    }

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
                globalConfigState: globalConfigState,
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
        .windowCloseConfirmation(
            shouldBlock: { globalConfigState.isDirty },
            onAttemptedClose: { pendingWindowClose = $0 }
        )
        .confirmationDialog(
            "Unsaved Changes", isPresented: Binding(
                get: { pendingCategory != nil || pendingWindowClose != nil },
                set: { if !$0 { pendingCategory = nil; pendingWindowClose = nil } }
            )
        ) {
            Button("Save") { Task { await saveThenProceed() } }
                .disabled(!globalConfigState.isValid)
            Button("Discard", role: .destructive) {
                globalConfigState.discardDraft()
                proceed()
            }
            Button("Cancel", role: .cancel) {
                pendingCategory = nil
                pendingWindowClose = nil
            }
        } message: {
            Text("You have unsaved settings changes.")
        }
    }

    private func requestCategoryChange(to newCategory: SettingsCategory) {
        guard newCategory != category else { return }
        if globalConfigState.isDirty {
            pendingCategory = newCategory
        } else {
            category = newCategory
        }
    }

    private func saveThenProceed() async {
        await globalConfigState.save()
        if globalConfigState.errorMessage == nil {
            proceed()
        } else {
            pendingCategory = nil
            pendingWindowClose = nil
        }
    }

    private func proceed() {
        if let pendingCategory {
            category = pendingCategory
        }
        pendingWindowClose?.close()
        pendingCategory = nil
        pendingWindowClose = nil
    }

    /// Routes every selection change through `requestCategoryChange`, rather than binding `List`
    /// straight to `$category` - the only way to gate a category switch on `globalConfigState`
    /// being dirty (ADR-0013), since nothing else observes this selection changing after the fact.
    private var categorySelection: Binding<SettingsCategory?> {
        Binding(
            get: { category },
            set: { newValue in
                guard let newValue else { return }
                requestCategoryChange(to: newValue)
            }
        )
    }

    /// Split into two sections rather than one flat list: Global and Maintenance configure the
    /// underlying `ddev` CLI itself, not just this app, and grouping them under their own "DDEV"
    /// header makes that distinction obvious at a glance instead of reading like more DDock
    /// preferences alongside General/Editor & Terminal/Project Folders.
    private var sidebar: some View {
        List(selection: categorySelection) {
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
        requestCategoryChange(to: entry.category)
    }
}

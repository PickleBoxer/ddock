import SwiftUI

/// Owns the single `ScrollViewReader`/`Form` pair for whichever category is selected. `scrollTo` is
/// never called inline - only reactively, from `.onChange`/`.onAppear`, once the target row exists
/// in the tree (confirmed necessary live; see the research doc's documented `ScrollViewReader`
/// restriction).
struct SettingsCategoryDetail: View {
    let category: SettingsCategory
    let toolchain: Toolchain
    let ddev: DDEV
    let shareProviderAvailability: ShareProviderAvailability
    /// Shared, hoisted to `SettingsView` (ADR-0013) - see `GlobalConfigState`'s own doc comment.
    let globalConfigState: GlobalConfigState
    var onRunOnboarding: () -> Void
    @Binding var pendingScrollID: String?
    @Binding var highlightedID: String?
    @Binding var highlightResetTask: Task<Void, Never>?

    private var operationLock: ProjectOperationLock { globalConfigState.operationLock }

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                categoryContent(proxy: proxy)
            }
            .formStyle(.grouped)
            .onChange(of: pendingScrollID) {
                scrollToPendingIfNeeded(proxy: proxy)
            }
            .safeAreaInset(edge: .bottom) {
                if category == .global || category == .sharing {
                    GlobalConfigSaveBar(state: globalConfigState)
                }
            }
        }
        .navigationTitle(category.title)
    }

    @ViewBuilder
    private func categoryContent(proxy: ScrollViewProxy) -> some View {
        switch category {
        case .general:
            GeneralSettingsSection(toolchain: toolchain, onRunOnboarding: onRunOnboarding, highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        case .apps:
            AppsSettingsSection(highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        case .projects:
            ProjectsSettingsSection(highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        case .global:
            GlobalSettingsSection(state: globalConfigState, highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        case .sharing:
            ShareSettingsSection(
                state: globalConfigState, shareProviderAvailability: shareProviderAvailability, highlightedID: highlightedID
            )
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        case .maintenance:
            MaintenanceSettingsSection(ddev: ddev, operationLock: operationLock, highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        }
    }

    private func scrollToPendingIfNeeded(proxy: ScrollViewProxy) {
        guard let targetID = pendingScrollID,
              settingsSearchIndex.first(where: { $0.id == targetID })?.category == category else { return }
        pendingScrollID = nil

        withAnimation {
            proxy.scrollTo(targetID, anchor: .center)
        }

        highlightResetTask?.cancel()
        highlightedID = targetID
        highlightResetTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation { highlightedID = nil }
        }
    }
}

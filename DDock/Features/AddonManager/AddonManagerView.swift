import SwiftUI

/// The singleton "Add-ons" window: a project picker plus a searchable, installed-first list of
/// DDEV add-ons. One window total (not keyed per project, unlike Project Detail/Logs) so switching
/// projects doesn't require closing and reopening it.
struct AddonManagerView: View {
    let projectStore: any ProjectListing
    let addonStore: AddonStore

    @State private var selectedProjectID: DDEVProjectRecord.ID?
    @State private var searchText = ""
    @State private var showingInstallSheet = false
    @State private var installSourceText = ""

    private var rows: [AddonRow] {
        guard let selectedProjectID else { return [] }
        let all = addonStore.rows(for: selectedProjectID)
        guard !searchText.isEmpty else { return all }
        return all.filter {
            $0.title.localizedStandardContains(searchText)
                || ($0.addon?.description.localizedStandardContains(searchText) ?? false)
        }
    }

    private var installedCount: Int {
        selectedProjectID.map { addonStore.installed(for: $0).count } ?? 0
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            controlBar
            Divider()
            content
        }
        .frame(minWidth: 560, minHeight: 480)
        .searchable(text: $searchText, prompt: "Search add-ons")
        .operationErrorAlert(addonStore.operationLock, for: selectedProjectID)
        .sheet(isPresented: $showingInstallSheet) {
            InstallFromURLSheet(sourceText: $installSourceText) { source in
                guard let selectedProjectID else { return }
                Task { await addonStore.install(source, for: selectedProjectID) }
            }
        }
        .toolbar {
            ToolbarItem {
                Button("Install from URL…", systemImage: "link.badge.plus") {
                    installSourceText = ""
                    showingInstallSheet = true
                }
            }
        }
        .task {
            await projectStore.fetchProjects()
            await addonStore.fetchCatalogIfNeeded()
            if selectedProjectID == nil {
                selectedProjectID = projectStore.projects.first?.id
            }
        }
        .onChange(of: addonStore.pendingSelection) {
            if let pending = addonStore.pendingSelection {
                selectedProjectID = pending
                addonStore.pendingSelection = nil
            }
        }
        .onChange(of: selectedProjectID) {
            if let selectedProjectID {
                Task { await addonStore.fetchInstalled(for: selectedProjectID) }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            TintedIcon(systemImage: "puzzlepiece.extension.fill", tint: .purple, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Add-ons")
                    .font(Theme.Typography.title)
                    .bold()
                Text("""
                Add optional services - like databases, caches, and search tools - to your \
                DDEV projects with one click. Installed add-ons can be updated or removed at \
                any time.
                """)
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(Theme.Spacing.lg)
    }

    private var controlBar: some View {
        HStack(spacing: Theme.Spacing.md) {
            Picker("Project", selection: $selectedProjectID) {
                ForEach(projectStore.projects) { project in
                    Text(project.name).tag(Optional(project.id))
                }
            }
            .labelsHidden()
            .frame(width: 180)

            Button("Refresh", systemImage: "arrow.clockwise") {
                Task {
                    await addonStore.fetchCatalog()
                    if let selectedProjectID { await addonStore.fetchInstalled(for: selectedProjectID) }
                }
            }
            .labelStyle(.iconOnly)
            .help("Refresh the add-on catalog")

            Spacer()

            Text("\(rows.count) add-ons · \(installedCount) installed")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.sm)
    }

    @ViewBuilder
    private var content: some View {
        if let selectedProjectID {
            if addonStore.isLoadingCatalog || addonStore.isLoadingInstalled(for: selectedProjectID) {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = addonStore.catalogError ?? addonStore.installedError(for: selectedProjectID) {
                ContentUnavailableView {
                    Label("Error Loading Add-ons", systemImage: error.symbolName)
                } description: {
                    Text(error.localizedDescription)
                } actions: {
                    Button("Retry") {
                        Task {
                            await addonStore.fetchCatalog()
                            await addonStore.fetchInstalled(for: selectedProjectID)
                        }
                    }
                }
            } else {
                List(rows) { row in
                    AddonListRow(row: row, projectID: selectedProjectID, addonStore: addonStore)
                }
                .listStyle(.plain)
            }
        } else {
            ContentUnavailableView("No DDEV Projects Found", systemImage: "puzzlepiece.extension")
        }
    }
}

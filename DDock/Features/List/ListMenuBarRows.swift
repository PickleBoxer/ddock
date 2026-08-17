import AppKit
import SwiftUI

/// A single project's row in the menu-bar panel. Owns its own hover state so hovering one row
/// doesn't force the whole panel to re-diff every other row.
struct ProjectRow: View {
    let project: DDEVProject
    let store: any ProjectListing & ProjectLifecycleControlling & ProjectMaintaining
    @Binding var openInError: LaunchError?
    @Binding var pendingDelete: DDEVProject.ID?
    let onSelect: () -> Void

    @State private var isHovering = false

    /// The trailing menu is a sibling of the row's `Button`, not nested inside it, so it keeps its
    /// own tap target instead of also triggering navigation.
    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Group {
                        if store.operationTracker.isPending(project.id) {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel("Action in progress")
                        } else {
                            Image(systemName: project.status.symbolName)
                                .foregroundStyle(project.status.tint)
                                .font(.callout)
                                .accessibilityLabel(project.status.displayName)
                        }
                    }
                    .frame(width: 16)

                    Text(project.name)
                        .font(Theme.Typography.body.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer()

                    ProjectTypeBadge(type: project.type, size: .compact)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("View project details")
            .accessibilityLabel("View details for \(project.name)")

            Menu {
                rowMenu
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 20)
            .help("More options")
            .accessibilityLabel("More options for \(project.name)")
        }
        .padding(.vertical, Theme.Spacing.sm)
        .padding(.horizontal, Theme.Spacing.md - Theme.Spacing.sm)
        .background {
            if isHovering {
                RoundedRectangle(cornerRadius: Theme.Radius.lg).fill(.quaternary)
            }
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu { rowMenu }
    }

    @ViewBuilder
    private var rowMenu: some View {
        ProjectActionMenu.lifecycle(for: project, store: store)
        Divider()
        ProjectActionMenu.debug(for: project, store: store, openInError: $openInError)
        Divider()
        ProjectActionMenu.openIn(for: project, openInError: $openInError)
        Divider()
        ProjectActionMenu.copy(for: project)
        Divider()
        ProjectActionMenu.maintenance(for: project, pendingDelete: $pendingDelete)
    }
}

/// A footer/tools row in the menu-bar panel. Owns its own hover state.
struct MenuFooterRow: View {
    let title: String
    var systemImage: String?
    /// A trailing disclosure-style accessory (e.g. `chevron.right`) - for rows that read as plain
    /// text at rest and only reveal their affordance via this accessory, like macOS's own
    /// Wi-Fi menu "Other Networks" row.
    var trailingSystemImage: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Group {
                    if let systemImage {
                        Label {
                            Text(title)
                        } icon: {
                            Image(systemName: systemImage)
                                .fontWeight(.semibold)
                        }
                    } else {
                        Text(title)
                    }
                }
                if let trailingSystemImage {
                    Spacer()
                    Image(systemName: trailingSystemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.Spacing.xs)
            .padding(.horizontal, Theme.Spacing.md - Theme.Spacing.sm)
            .background {
                if isHovering {
                    RoundedRectangle(cornerRadius: Theme.Radius.lg).fill(.quaternary)
                }
            }
            .contentShape(Rectangle())
        }
        // Self-contained rather than relying on an ambient `.buttonStyle(.plain)` from whichever
        // parent happens to set it - `content`'s project-list `VStack` never did, so this row
        // rendered with the default bordered macOS button chrome (an always-on background) until
        // this was added directly here.
        .buttonStyle(.plain)
        .padding(.horizontal, Theme.Spacing.sm)
        .onHover { isHovering = $0 }
    }
}

/// One entry in a `MenuFooterMenu`'s real `NSMenu`.
struct MenuFooterMenuItem {
    let title: String
    let systemImage: String
    let action: () -> Void
}

/// Routes an `NSMenuItem`'s target-action to a Swift closure - `NSMenuItem` has no closure-based
/// API, only target/selector. Kept alive for the duration of `NSMenu.popUp`'s (synchronous,
/// blocking) tracking session by ordinary ARC, since it's a local in `MenuFooterMenu.showMenu()`.
private final class MenuActionTarget: NSObject {
    private let actions: [() -> Void]

    init(actions: [() -> Void]) {
        self.actions = actions
    }

    @objc func performAction(_ sender: NSMenuItem) {
        actions[sender.tag]()
    }
}

/// Hands back its own backing `NSView` so `MenuFooterMenu` can pop a real `NSMenu` up at this
/// location.
private struct MenuAnchor: NSViewRepresentable {
    let box: ViewBox

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        box.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Plain reference holder, not `@Observable` - deliberately outside SwiftUI's observation graph.
/// `makeNSView` runs mid view-update; writing to `@State`/`@Observable` state from there risks the
/// same "AttributeGraph: setting value during update" crash fixed elsewhere in this app
/// (`ProjectStore.xdebugStatusLoadables`). A plain, unobserved property has nothing to invalidate.
private final class ViewBox {
    var view: NSView?
}

/// A footer/tools row that opens a real `NSMenu` instead of firing an action directly.
///
/// SwiftUI's own `Menu` ties its click target to its label's own intrinsic size - confirmed live
/// that stretching it, or replacing its label to stretch instead, breaks click registration
/// entirely, which conflicts with wanting the whole row clickable. A genuine `NSMenu.popUp` has no
/// such constraint: this is a plain, full-row-clickable `Button` (identical chrome/hover to
/// `MenuFooterRow`) whose action pops up a real menu, giving both full-row clicking and standard
/// native submenu chrome/hover in one control.
struct MenuFooterMenu: View {
    let title: String
    let systemImage: String
    let items: [MenuFooterMenuItem]

    @State private var isHovering = false
    @State private var anchorBox = ViewBox()

    var body: some View {
        Button(action: showMenu) {
            HStack {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: systemImage)
                        .fontWeight(.semibold)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.Spacing.xs)
            .padding(.horizontal, Theme.Spacing.md - Theme.Spacing.sm)
            .background {
                if isHovering {
                    RoundedRectangle(cornerRadius: Theme.Radius.lg).fill(.quaternary)
                }
            }
            .background(MenuAnchor(box: anchorBox).frame(width: 0, height: 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Theme.Spacing.sm)
        .onHover { isHovering = $0 }
    }

    private func showMenu() {
        guard let view = anchorBox.view else { return }
        let menu = NSMenu()
        let target = MenuActionTarget(actions: items.map(\.action))
        menu.items = items.enumerated().map { index, item in
            let menuItem = NSMenuItem(
                title: item.title, action: #selector(MenuActionTarget.performAction), keyEquivalent: ""
            )
            menuItem.image = NSImage(systemSymbolName: item.systemImage, accessibilityDescription: nil)
            menuItem.target = target
            menuItem.tag = index
            return menuItem
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height), in: view)
    }
}

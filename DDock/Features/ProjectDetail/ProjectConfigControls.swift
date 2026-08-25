import AppKit
import SwiftUI

/// A single project-root-scoped path field (`docroot`, `composer_root`) - populated exclusively via
/// a folder picker rooted at the project directory, never a manually typed path (ADR-0014,
/// "Project-root boundary" in `CONTEXT.md`). `path` is stored relative to `approot`, `""` meaning
/// the project root itself.
struct FolderPickerRow: View {
    let approot: String
    @Binding var path: String
    @Binding var pickerError: String?

    var body: some View {
        HStack {
            Text(path.isEmpty ? "(project root)" : path)
                .foregroundStyle(path.isEmpty ? .secondary : .primary)
            Spacer()
            Button("Choose…", action: choose)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: approot, isDirectory: true)
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.urls.first else { return }
        guard let relative = DDEVConfigValidation.relativePath(url.path, from: approot) else {
            pickerError = "Choose a folder inside the project."
            return
        }
        pickerError = nil
        path = relative
    }
}

/// The shared shell for every multi-entry Project Config list (additional hostnames/FQDNs, web
/// environment, upload dirs): a native macOS `List` for the rows, above a footer toolbar with add
/// (+) and remove (-) buttons - mirrors macOS System Settings' own editable lists (e.g. Network >
/// DNS Servers) and Xcode's key/value tables. Selection is `List`'s own `selection:` binding, not a
/// hand-rolled tap gesture: `List` on macOS is genuinely NSTableView-backed, so its selection is a
/// first-class piece of table state that a click anywhere in a row (including directly into an
/// embedded `TextField`) updates reliably, and that a `TextField` losing focus never resets - the
/// two failure modes every gesture-based version of this hit (ADR-0014 addendum; see git history
/// for the abandoned `.onTapGesture`/`.simultaneousGesture`/`@FocusState` attempts).
struct MacListCard<RowContent: View>: View {
    /// Caps how tall the list grows before it scrolls instead - tall enough for a handful of rows
    /// without letting an empty or single-row list collapse to nothing. Not stored on the generic
    /// type itself (Swift doesn't allow static stored properties there).
    private static var rowHeight: CGFloat { 24 }
    private static var maxVisibleRows: Int { 5 }

    let rowCount: Int
    @Binding var selection: Int?
    let onAdd: () -> Void
    let onRemove: () -> Void
    @ViewBuilder let row: (Int) -> RowContent

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(0..<rowCount, id: \.self) { index in
                    row(index)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(height: CGFloat(max(1, min(rowCount, Self.maxVisibleRows))) * Self.rowHeight + Theme.Spacing.sm)
            Divider()
            HStack(spacing: 0) {
                Button("Add", systemImage: "plus", action: onAdd)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    // `.buttonStyle(.plain)` only hit-tests the glyph itself by default - the
                    // explicit `.contentShape` extends the actual clickable area to the full frame
                    // rather than just the small icon inside it.
                    .frame(width: 32, height: 24)
                    .contentShape(Rectangle())
                Divider().frame(height: 12)
                Button("Remove", systemImage: "minus", action: onRemove)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .frame(width: 32, height: 24)
                    .contentShape(Rectangle())
                    .disabled(selection == nil)
                Spacer()
            }
            .padding(.horizontal, Theme.Spacing.xs)
            .padding(.vertical, Theme.Spacing.xs)
        }
        .background(Theme.Colors.cardBackground)
        .clipShape(.rect(cornerRadius: Theme.Radius.lg))
    }
}

/// A row's editable text - always a live `TextField`, matching Apple's own `TextField`
/// documentation ("Text field prompts") for a macOS form field: the prompt renders as placeholder
/// text directly inside an always-editable field. Purely presentational - `MacListCard`'s `List`
/// owns selection, so this doesn't need to know about it.
struct EditableTextCell: View {
    @Binding var text: String
    var placeholder: String = ""
    var isValid = true

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .foregroundStyle(isValid ? .primary : Theme.Colors.error)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The list-of-paths counterpart to `FolderPickerRow` (`upload_dirs`) - every row is added via the
/// same project-root-scoped folder picker, never typed, so rows are plain, non-editable text.
struct FolderPathListEditor: View {
    let approot: String
    @Binding var paths: [String]
    @Binding var pickerError: String?
    @State private var selection: Int?

    var body: some View {
        MacListCard(rowCount: paths.count, selection: $selection, onAdd: addFolder, onRemove: removeSelected) { index in
            Text(paths[index].isEmpty ? "(project root)" : paths[index])
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: approot, isDirectory: true)
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.urls.first else { return }
        guard let relative = DDEVConfigValidation.relativePath(url.path, from: approot) else {
            pickerError = "Choose a folder inside the project."
            return
        }
        pickerError = nil
        guard !paths.contains(relative) else { return }
        paths.append(relative)
        selection = paths.count - 1
    }

    private func removeSelected() {
        guard let selection, paths.indices.contains(selection) else { return }
        paths.remove(at: selection)
        self.selection = nil
    }
}

/// A `MacListCard` of `EditableTextCell` rows for a free-text-but-format-validated list field
/// (additional hostnames/FQDNs) - replaces the former single comma-separated `TextField`.
struct MacListCardEditor: View {
    let placeholder: String
    @Binding var entries: [String]
    let isValid: (String) -> Bool
    let errorText: String
    @State private var selection: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            MacListCard(rowCount: entries.count, selection: $selection, onAdd: addRow, onRemove: removeSelected) { index in
                EditableTextCell(text: $entries[index], placeholder: placeholder, isValid: isValid(entries[index]))
            }
            if entries.contains(where: { !isValid($0) }) {
                Text(errorText)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }
        }
    }

    private func addRow() {
        entries.append("")
        selection = entries.count - 1
    }

    /// Deferred to the next run-loop turn rather than removed in the same synchronous pass as
    /// clearing `selection` - if the removed row's `TextField` still holds actual keyboard focus,
    /// its own focus-resignation commit reading/writing its binding at an index that's already
    /// gone is a real crash, not just a glitch (confirmed live: removing a never-blurred row - one
    /// just added or just edited - is exactly when this hits).
    private func removeSelected() {
        guard let index = selection, entries.indices.contains(index) else { return }
        selection = nil
        Task { @MainActor in
            guard entries.indices.contains(index) else { return }
            entries.remove(at: index)
        }
    }
}

/// The `web_environment` counterpart to `MacListCardEditor` - two `EditableTextCell`s per row (Key,
/// Value), matching Xcode's own key/value tables (e.g. the scheme editor's environment variables),
/// rather than one field holding the raw `"KEY=value"` string. The stored model stays that same
/// `"KEY=value"` string per entry - only the row's presentation splits it in two, joining back on
/// every edit.
struct EnvironmentListEditor: View {
    @Binding var entries: [String]
    @State private var selection: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            MacListCard(rowCount: entries.count, selection: $selection, onAdd: addRow, onRemove: removeSelected) { index in
                HStack(spacing: Theme.Spacing.xs) {
                    EditableTextCell(text: keyBinding(at: index), placeholder: "Key")
                    Text("=")
                        .foregroundStyle(.secondary)
                    EditableTextCell(text: valueBinding(at: index), placeholder: "Value")
                }
            }
            if entries.contains(where: { !DDEVConfigValidation.isValidEnvironmentEntry($0) }) {
                Text("Every entry needs a valid KEY=value.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }
        }
    }

    private func addRow() {
        entries.append("=")
        selection = entries.count - 1
    }

    /// See `MacListCardEditor.removeSelected()` - same deferred-removal fix, same reason.
    private func removeSelected() {
        guard let index = selection, entries.indices.contains(index) else { return }
        selection = nil
        Task { @MainActor in
            guard entries.indices.contains(index) else { return }
            entries.remove(at: index)
        }
    }

    private func keyBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { Self.key(of: entries[index]) },
            set: { entries[index] = "\($0)=\(Self.value(of: entries[index]))" }
        )
    }

    private func valueBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { Self.value(of: entries[index]) },
            set: { entries[index] = "\(Self.key(of: entries[index]))=\($0)" }
        )
    }

    private static func key(of entry: String) -> String {
        String(entry.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    private static func value(of entry: String) -> String {
        let parts = entry.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count > 1 ? String(parts[1]) : ""
    }
}

/// A free-text field with a menu of curated suggestions (`nodejs_version`, `composer_version`) -
/// these aren't a closed enum (DDEV documents "or any version"), so a plain `Picker` would be
/// dishonest to what's actually valid; this keeps free entry while surfacing the values `ddev`
/// itself hints at (ADR-0014).
struct HintedComboBoxField: View {
    @Binding var text: String
    let hints: [String]

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            TextField("", text: $text)
                .labelsHidden()
            Menu {
                ForEach(hints, id: \.self) { hint in
                    Button(hint) { text = hint }
                }
            } label: {
                Image(systemName: "chevron.down")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(hints.isEmpty)
        }
    }
}

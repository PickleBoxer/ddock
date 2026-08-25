import SwiftUI

/// A `LabeledContent` toggle row, gated on `isLoading` like every other field on this page.
struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    let isLoading: Bool

    var body: some View {
        LabeledContent(title) {
            LoadableContent(isLoading: isLoading) {
                Toggle("", isOn: $isOn)
                    .labelsHidden()
            }
        }
    }
}

/// Title above, content spanning the full row width below - unlike `LabeledContent`'s
/// label-left/value-right split, which squeezes a multi-row `MacListCard` into whatever's left of
/// the label column. Matches macOS System Settings' own layout for a list field (e.g. Network >
/// DNS Servers: the field's name sits above the list, not beside it).
struct StackedFieldRow<Value: View>: View {
    let title: String
    let isLoading: Bool
    @ViewBuilder let value: () -> Value

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
            LoadableContent(isLoading: isLoading, content: value)
        }
    }
}

/// A `LabeledContent` `Picker` row over a completion-sourced value list (ADR-0014) - the currently
/// selected value is always folded into `options`, even if it hasn't arrived from `ddev
/// __complete` yet, or isn't in that list at all (an older/newer version than this `ddev`
/// currently offers, but still valid on disk) - so the row never shows a blank or invalid
/// selection.
struct ConfigPickerRow: View {
    let title: String
    @Binding var selection: String
    let options: [String]
    let isLoading: Bool
    var label: (String) -> String = { $0 }

    var body: some View {
        LabeledContent(title) {
            LoadableContent(isLoading: isLoading) {
                Picker("", selection: $selection) {
                    ForEach(optionsIncludingCurrent, id: \.self) { option in
                        Text(label(option)).tag(option)
                    }
                }
                .labelsHidden()
            }
        }
    }

    private var optionsIncludingCurrent: [String] {
        guard !selection.isEmpty, !options.contains(selection) else { return options }
        return options + [selection]
    }
}

/// Mirrors the former `ShareProviderRow`'s exact 3-way shape (ngrok / Cloudflared / Use Global
/// Default) - ticket 07's acceptance criterion that this behaves identically to the picker it
/// replaces. Not a plain `ConfigPickerRow`: it needs a per-option `.disabled()` from
/// `shareProviderAvailability`, which that generic row doesn't support.
struct ShareDefaultProviderRow: View {
    static let useGlobalDefaultTag = "useGlobalDefault"

    @Binding var shareDefaultProvider: String
    let shareProviderAvailability: ShareProviderAvailability
    let isLoading: Bool

    var body: some View {
        LabeledContent("Default Share Provider") {
            LoadableContent(isLoading: isLoading) {
                Picker("", selection: binding) {
                    Text("Use Global Default").tag(Self.useGlobalDefaultTag)
                    ForEach(DDEVTerminalCommand.ShareProvider.allCases, id: \.self) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                            .disabled(!shareProviderAvailability.isAvailable(provider))
                    }
                }
                .labelsHidden()
            }
        }
    }

    /// An empty stored value means never explicitly set - `ddev` falls back to the global default.
    private var binding: Binding<String> {
        Binding(
            get: { shareDefaultProvider.isEmpty ? Self.useGlobalDefaultTag : shareDefaultProvider },
            set: { newValue in
                let provider = DDEVTerminalCommand.ShareProvider(rawValue: newValue)
                shareDefaultProvider = provider?.rawValue ?? ""
            }
        )
    }
}

/// Save/Close, matching `DatabaseDetailView`'s own footer (Back button,
/// `.bordered`/`.large`/`.roundedRectangle`) - `ProjectConfigView` mirrors that page's structure
/// end to end, not just its sidebar/detail layout.
struct ProjectConfigFooter: View {
    let isSaving: Bool
    let isSaveDisabled: Bool
    let onClose: () -> Void
    let onSave: () -> Void

    var body: some View {
        HStack {
            Button("Back", systemImage: "chevron.left", action: onClose)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle)
            Spacer()
            if isSaving {
                ProgressView().controlSize(.small)
            }
            Button("Save", action: onSave)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle)
                .disabled(isSaveDisabled)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.lg)
    }
}

/// Shown when a successful Save leaves the project's containers still running the old
/// configuration - DDEV only applies most config changes on next start/restart.
struct ProjectConfigRestartBanner: View {
    let onRestart: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack {
            Label("Restart this project for these changes to take effect.", systemImage: "arrow.triangle.2.circlepath")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.caution)
            Spacer()
            Button("Restart Project", action: onRestart)
                .controlSize(.small)
            Button("Dismiss", systemImage: "xmark", action: onDismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
        }
        .padding()
        .background(.bar)
    }
}

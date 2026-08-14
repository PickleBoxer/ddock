import SwiftUI

/// Manual "install from URL" affordance - a bare GitHub repo shorthand or tarball URL, no
/// version/branch/PR flags exposed (out of scope for this feature, per the map's Destination).
struct InstallFromURLSheet: View {
    @Binding var sourceText: String
    let onInstall: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Install from URL")
                .font(Theme.Typography.title)
                .bold()
            Text("Paste a GitHub repo (owner/repo) or a tarball URL.")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
            TextField("owner/repo or URL", text: $sourceText)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Install") {
                    onInstall(sourceText)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(sourceText.isEmpty)
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(width: 380)
    }
}

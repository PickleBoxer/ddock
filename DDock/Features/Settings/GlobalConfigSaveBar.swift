import SwiftUI

/// Persistent bottom bar for the Global and Sharing settings panes (ADR-0013) - shared, since both
/// panes edit the same hoisted `GlobalConfigState` Draft. No bulk restart action here, unlike
/// `ProjectConfigView`'s per-project equivalent: a global write can affect every running project's
/// containers, and offering one "restart everything" button is a separate feature with its own
/// design (see ADR-0013's considered options), so this only ever shows a plain text nudge.
struct GlobalConfigSaveBar: View {
    @Bindable var state: GlobalConfigState

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if state.showRestartBanner && state.hasRunningProjects {
                HStack {
                    Label("Restart any running projects for these changes to take effect.", systemImage: "arrow.triangle.2.circlepath")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.caution)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark") {
                        state.showRestartBanner = false
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Spacer()
                if state.operationLock.isSystemWideLocked {
                    ProgressView().controlSize(.small)
                }
                Button("Save") { Task { await state.save() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!state.isDirty || !state.isValid || state.operationLock.isSystemWideLocked)
            }
        }
        .padding()
        .background(.bar)
    }
}

import Observation

/// Mirrors `OpenInService`'s persisted editor/terminal choice as `@Observable` state a `Picker`
/// can bind to directly - `SettingsView` and `OnboardingWizardView` each hand-rolled this mirror
/// (a `@State` seed plus a write-through `Binding`) before this existed.
@Observable
@MainActor
final class EditorTerminalPreference {
    var editorBundleID: String? = OpenInService.selectedEditorBundleID {
        didSet { OpenInService.selectedEditorBundleID = editorBundleID }
    }

    /// `nil` is a meaningful, intentional "Automatic" state here, not just unset - see
    /// `OpenInService.selectedTerminalBundleID`.
    var terminalBundleID: String? = OpenInService.selectedTerminalBundleID {
        didSet { OpenInService.selectedTerminalBundleID = terminalBundleID }
    }
}

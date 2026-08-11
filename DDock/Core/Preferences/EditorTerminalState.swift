import Observation

/// Mirrors `OpenInService`'s persisted editor/terminal choice as `@Observable` state.
@Observable
@MainActor
final class EditorTerminalState {
    var editorBundleID: String? = OpenInService.selectedEditorBundleID {
        didSet { OpenInService.selectedEditorBundleID = editorBundleID }
    }

    /// `nil` means "Automatic," not unset.
    var terminalBundleID: String? = OpenInService.selectedTerminalBundleID {
        didSet { OpenInService.selectedTerminalBundleID = terminalBundleID }
    }
}

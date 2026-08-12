import Observation

/// Mirrors `EditorLauncher`/`TerminalLauncher`'s persisted app choice as `@Observable` state.
@Observable
@MainActor
final class EditorTerminalState {
    var editorBundleID: String? = EditorLauncher.selectedEditorBundleID {
        didSet { EditorLauncher.selectedEditorBundleID = editorBundleID }
    }

    /// `nil` means "Automatic," not unset.
    var terminalBundleID: String? = TerminalLauncher.selectedTerminalBundleID {
        didSet { TerminalLauncher.selectedTerminalBundleID = terminalBundleID }
    }
}

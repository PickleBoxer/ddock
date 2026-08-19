import Foundation

/// Failure launching a project's editor or terminal - shared by `EditorLauncher` and
/// `TerminalLauncher` so a caller can show one alert regardless of which one failed.
enum LaunchError: Error {
    case noDefaultEditor
    case editorNotFound(name: String)
    case editorLaunchFailed(underlying: Error)
    case selectedTerminalNotFound(name: String)
    case terminalNotFound
    case scriptWriteFailed(underlying: Error)
    case terminalLaunchFailed(underlying: Error)
}

extension LaunchError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noDefaultEditor:
            "No default code editor is set. Choose one in Settings."
        case .editorNotFound(let name):
            "\(name) could not be found. It may have been moved or uninstalled."
        case .editorLaunchFailed(let underlying):
            "Couldn't launch the editor: \(underlying.localizedDescription)"
        case .selectedTerminalNotFound(let name):
            "\(name) could not be found. It may have been moved or uninstalled."
        case .terminalNotFound:
            "No terminal application could be found."
        case .scriptWriteFailed(let underlying):
            "Couldn't prepare the terminal command: \(underlying.localizedDescription)"
        case .terminalLaunchFailed(let underlying):
            "Couldn't launch the terminal: \(underlying.localizedDescription)"
        }
    }
}

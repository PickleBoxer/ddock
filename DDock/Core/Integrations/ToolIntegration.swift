import Foundation

/// `.unreachable` only ever applies to `.docker` (CLI present, daemon not running).
enum ToolStatus: Sendable {
    case notInstalled
    case unreachable
    case ready
}

/// Shared contract for tool detection - `Toolchain` delegates to whichever integration owns each
/// tool instead of holding tool-specific detection logic itself.
protocol ToolIntegration: Sendable {
    func status() async -> ToolStatus
}

struct AllToolStatuses: Sendable {
    let ddev: ToolStatus
    let homebrew: ToolStatus
    let docker: ToolStatus

    func status(for tool: Toolchain.Tool) -> ToolStatus {
        switch tool {
        case .homebrew: homebrew
        case .docker: docker
        case .ddev: ddev
        }
    }
}

import SwiftUI

/// Shared by Onboarding and Settings, so a tool's readiness reads the same in both places.
extension ToolStatus {
    var symbolName: String {
        switch self {
        case .ready: "checkmark.circle.fill"
        case .unreachable: "exclamationmark.triangle.fill"
        case .notInstalled: "xmark.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .ready: .green
        case .unreachable: .yellow
        case .notInstalled: .secondary
        }
    }

    var caption: String {
        switch self {
        case .ready: "Ready"
        case .unreachable: "Installed, but not running"
        case .notInstalled: "Not installed"
        }
    }
}

import SwiftUI

/// Shows a small spinner in place of `content` until `isLoading` becomes `false` - the shared
/// "waiting on the initial `ddev` fetch" pattern used by every field on the Global Settings and
/// Project Config pages.
struct LoadableContent<Content: View>: View {
    let isLoading: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        if isLoading {
            ProgressView()
                .controlSize(.small)
        } else {
            content()
        }
    }
}

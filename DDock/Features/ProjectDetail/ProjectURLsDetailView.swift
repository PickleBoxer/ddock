import SwiftUI

/// A pushed `NavigationStack` destination, not a standalone window.
struct ProjectURLsDetailView: View {
    let projectName: String
    let urls: [String]

    var body: some View {
        Form {
            Section {
                ForEach(urls, id: \.self) { url in
                    if let linkURL = URL(string: url) {
                        Link(destination: linkURL) {
                            Label(url, systemImage: url.hasPrefix("https") ? "lock.fill" : "globe")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("URLs")
        .navigationSubtitle(projectName)
    }
}

#Preview {
    NavigationStack {
        ProjectURLsDetailView(
            projectName: "myproject",
            urls: [
                "https://myproject.ddev.site",
                "https://myproject.ddev.site:8443",
                "http://myproject.ddev.site:8080"
            ]
        )
    }
}

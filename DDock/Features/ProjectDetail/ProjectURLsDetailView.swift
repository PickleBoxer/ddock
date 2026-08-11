import SwiftUI

/// A pushed `NavigationStack` destination, not a standalone window.
struct ProjectURLsDetailView: View {
    let urls: [String]

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    TintedIcon(systemImage: "network", tint: .blue, size: 60)
                    Text("URLs")
                        .font(.title2)
                        .bold()
                    Text("\(urls.count) URL\(urls.count == 1 ? "" : "s")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Spacing.sm)
            }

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
    }
}

#Preview {
    NavigationStack {
        ProjectURLsDetailView(urls: [
            "https://myproject.ddev.site",
            "https://myproject.ddev.site:8443",
            "http://myproject.ddev.site:8080"
        ])
    }
}

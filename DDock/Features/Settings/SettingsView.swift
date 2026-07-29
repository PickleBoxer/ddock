//
//  SettingsView.swift
//  DDock
//
//  Created by Matic Vertačnik on 28. 7. 2026.
//

import SwiftUI

struct SettingsView: View {
    @AppStorage("launchAtLogin") private var launchAtLogin: Bool = false
    @State private var detectedPath: String = "Searching..."
    
    var body: some View {
        Form {
            Section(header: Text("System Information").font(.headline)) {
                HStack {
                    Text("DDEV Location:")
                    Spacer()
                    Text(detectedPath)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled) // Allows users to copy-paste the path if needed
                }
            }
            
            Section {
                Toggle("Launch DDock at login", isOn: $launchAtLogin)
            }
        }
        .padding(20)
        .task {
            // Evaluates where DDEV lives as soon as the settings pane renders
            if let path = await ShellService.findDDEVPath() {
                detectedPath = path
            } else {
                detectedPath = "Not Found"
            }
        }
    }
}

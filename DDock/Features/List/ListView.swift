//
//  ListView.swift
//  DDock
//
//  Created by Matic Vertačnik on 28. 7. 2026.
//

import SwiftUI

/// `model` is shared, injected state - see `AppDelegate.projectsModel` - not owned here, so this
/// view and the menu bar's status preview both read/refresh the same data.
struct ListView: View {
    let model: ListModel

    var body: some View {
        VStack(spacing: 0) {
            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = model.error {
                VStack(spacing: 8) {
                    Text("Error Loading Projects")
                        .font(.headline)
                        .foregroundColor(.red)
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    switch error {
                    case .notInstalled:
                        Link("Install DDEV", destination: URL(string: "https://ddev.com/get-started/")!)
                    case .invalidOutput:
                        Button("Retry") {
                            Task { await model.fetchProjects() }
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.projects) { project in
                    ProjectRow(project: project)
                }
            }
        }
    }
}

struct ProjectRow: View {
    let project: DDEVProject

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(project.isRunning ? Color.green : Color.secondary)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(project.name)
                    .font(.body)
                if let url = project.primaryURL, !url.isEmpty {
                    Text(url)
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    Text(project.location)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
            
            Text(project.type.uppercased())
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundColor(.secondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Color(.controlBackgroundColor))
                .cornerRadius(4)
        }
        .padding(.vertical, 2)
    }
}

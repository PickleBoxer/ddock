//
//  ListModel.swift
//  DDock
//
//  Created by Matic Vertačnik on 28. 7. 2026.
//

import SwiftUI

@Observable
@MainActor
final class ListModel {
    var projects: [DDEVProject] = []
    var isLoading = false
    var errorMessage: String? = nil
    
    func fetchProjects() async {
        isLoading = true
        errorMessage = nil
        
        let rawOutput = await ShellService.runDDEVCommand("list -j")
        
        // FIX: Clean the raw string output to remove trailing \n or spaces
        let cleanOutput = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let data = cleanOutput.data(using: .utf8) else {
            self.errorMessage = "Failed to convert terminal string stream."
            self.isLoading = false
            return
        }
        
        do {
            let response = try JSONDecoder().decode(DDEVListResponse.self, from: data)
            self.projects = response.raw
        } catch {
            // Detailed strict error reporting
            self.errorMessage = "Decoding Error: \(error.localizedDescription)"
            self.projects = []
        }
        isLoading = false
    }
}

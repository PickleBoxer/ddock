//
//  ShellService.swift
//  DDock
//
//  Created by Matic Vertačnik on 28. 7. 2026.
//

import Foundation

struct ShellService: Sendable {
    /// Common paths where DDEV gets installed on macOS (Homebrew ARM, Homebrew Intel, MacPorts, Manual installation)
    private static let commonPaths = [
        "/opt/homebrew/bin/ddev",  // Apple Silicon Homebrew
        "/usr/local/bin/ddev",     // Intel Mac Homebrew / Manual
        "/opt/local/bin/ddev"      // MacPorts
    ]
    
    /// Finds the absolute path of the ddev executable automatically
    static func findDDEVPath() async -> String? {
        // 1. Quick check for standard locations to avoid shell overhead
        let fileManager = FileManager.default
        for path in commonPaths {
            if fileManager.fileExists(atPath: path) {
                return path
            }
        }
        
        // 2. Fallback: Ask the system shell via `which`
        let resolvedPath = await runRawCommand("which ddev").trimmingCharacters(in: .whitespacesAndNewlines)
        if !resolvedPath.isEmpty && !resolvedPath.contains("not found") && !resolvedPath.contains("Error") {
            return resolvedPath
        }
        
        return nil
    }
    
    /// Executes a system command with an automatically detected DDEV path
    static func runDDEVCommand(_ arguments: String) async -> String {
        guard let ddevPath = await findDDEVPath() else {
            return "Error: DDEV could not be found automatically. Please ensure Homebrew or DDEV is installed."
        }
        
        // Execute the exact binary file directly with arguments
        return await runRawCommand("\(ddevPath) \(arguments)")
    }
    
    /// Base helper to execute any raw shell script string
    private static func runRawCommand(_ command: String) async -> String {
        let task = Process()
        let pipe = Pipe()
        
        task.standardOutput = pipe
        task.standardError = pipe
        task.arguments = ["-c", command]
        task.launchPath = "/bin/zsh"
        
        var environment = ProcessInfo.processInfo.environment
        // Seed path variables so 'which' or system tasks can evaluate environments correctly
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/opt/local/bin:" + (environment["PATH"] ?? "")
        task.environment = environment
        
        do {
            try task.run()
            let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
            task.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return "Error: \(error.localizedDescription)"
        }
    }
}

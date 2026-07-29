//
//  DDEVProject.swift
//  DDock
//
//  Created by Matic Vertačnik on 28. 7. 2026.
//

import Foundation

struct DDEVProject: Identifiable, Sendable, Decodable {
    // Required for SwiftUI List components
    let id = UUID()
    
    let name: String
    let status: String
    let primaryUrl: String?
    let type: String
    
    // Explicit map matching the exact keys found in DDEV's "raw" payload array
    enum CodingKeys: String, CodingKey {
        case name
        case status
        case primaryUrl = "primary_url"
        case type
    }
    
    var isRunning: Bool {
        status.lowercased() == "running" || status.lowercased().contains("ok")
    }
}

/// Matches the root wrapper mapping of the raw terminal execution
struct DDEVListResponse: Sendable, Decodable {
    let level: String
    let msg: String
    let raw: [DDEVProject]
    let time: String
}

//
//  DDockApp.swift
//  DDock
//
//  Created by Matic Vertačnik on 28. 7. 2026.
//

import SwiftUI

@main
struct DDockApp: App {
    @Environment(\.openWindow) private var openWindow
    
    var body: some Scene {
        // The main Menu Bar item
        MenuBarExtra("DDock", systemImage: "shippingbox.fill") {
            Button("Show Project List...") {
                openWindow(id: "project-list-window")
                NSApp.activate()
            }
            .keyboardShortcut("p")

            Button("About DDock") {
                openWindow(id: "about-window")
                NSApp.activate()
            }
            
            SettingsLink {
                Text("Settings...")
            }
            .keyboardShortcut(",")
            
            Divider()
            
            Button("Quit DDock") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        
        // Settings Window (Native macOS template)
        Settings {
            SettingsView()
                .frame(width: 350, height: 180)
        }
        
        // About Window
        Window("About DDock", id: "about-window") {
            AboutView()
                .frame(width: 280, height: 160)
        }.windowResizability(.contentSize) // Prevents resizing
        
        // Project List
        Window("DDock Project List", id: "project-list-window") {
            ListView()
                .frame(minWidth: 400, minHeight: 250)
        }
    }
}

//
//  AboutView.swift
//  DDock
//
//  Created by Matic Vertačnik on 28. 7. 2026.
//

import Foundation
import SwiftUI

struct AboutView: View {
    private var versionString: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        return "Version \(version)"
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "shippingbox.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 48, height: 48)
                .foregroundStyle(Color.accentColor)

            VStack(spacing: 4) {
                Text("DDock")
                    .font(Theme.Typography.title)
                    .bold()
                Text(versionString)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            
            Text("A lightweight DDEV companion for macOS.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(Theme.Materials.window, for: .window)
    }
}

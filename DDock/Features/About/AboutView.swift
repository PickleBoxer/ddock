//
//  AboutView.swift
//  DDock
//
//  Created by Matic Vertačnik on 28. 7. 2026.
//

import SwiftUI

struct AboutView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "shippingbox.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 48, height: 48)
                .foregroundColor(.accentColor)
            
            VStack(spacing: 4) {
                Text("DDock")
                    .font(.title2)
                    .bold()
                Text("Version 1.0.0")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Text("A lightweight DDEV companion for macOS.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .padding()
    }
}

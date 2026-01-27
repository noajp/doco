//======================================================================
// MARK: - ClusterPin.swift
// Purpose: Cluster pin for displaying multiple posts at far zoom levels
// Path: DoCo/Views/Components/ClusterPin.swift
//======================================================================

import SwiftUI

struct ClusterPin: View {
    let postCount: Int
    let onTap: () -> Void

    private let diameter: CGFloat = 50

    var body: some View {
        Button(action: onTap) {
            ZStack {
                // Glass effect background
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: diameter, height: diameter)
                    .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 3)

                // Inner white circle
                Circle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: diameter - 6, height: diameter - 6)

                // Post count
                Text("\(postCount)")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.black)
            }
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        Color.black
        VStack(spacing: 20) {
            ClusterPin(postCount: 5) {}
            ClusterPin(postCount: 23) {}
            ClusterPin(postCount: 142) {}
        }
    }
}

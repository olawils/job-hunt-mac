import SwiftUI
import AppKit

/// Always-dark look: a near-black base, native materials for panels, one hairline for glass edges.
enum Theme {
    static let baseNS = NSColor(srgbRed: 0.059, green: 0.063, blue: 0.071, alpha: 1)   // #0F1012
    static let base = Color(nsColor: baseNS)
    static let hairline = Color.white.opacity(0.08)
    static let radius: CGFloat = 8
}

extension View {
    /// A native glass panel with the shared hairline edge.
    func glassPanel(_ material: Material = .regularMaterial) -> some View {
        background(material, in: RoundedRectangle(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline))
    }
}

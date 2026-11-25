import AppKit
import SwiftUI

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

enum Theme {
    /// Solid green used for fills such as the send button and primary actions.
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(srgbRed: 0.16, green: 0.42, blue: 0.31, alpha: 1)
            : NSColor(srgbRed: 0.09, green: 0.34, blue: 0.24, alpha: 1)
    })

    /// Green used for icons and text, with enough contrast in both appearances.
    static let accentText = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(srgbRed: 0.48, green: 0.78, blue: 0.64, alpha: 1)
            : NSColor(srgbRed: 0.09, green: 0.34, blue: 0.24, alpha: 1)
    })

    static let panelBackground = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(srgbRed: 0.105, green: 0.11, blue: 0.108, alpha: 1)
            : NSColor(srgbRed: 0.97, green: 0.97, blue: 0.955, alpha: 1)
    })

    static let sageWash = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(srgbRed: 0.10, green: 0.15, blue: 0.12, alpha: 1)
            : NSColor(srgbRed: 0.90, green: 0.95, blue: 0.91, alpha: 1)
    })
}

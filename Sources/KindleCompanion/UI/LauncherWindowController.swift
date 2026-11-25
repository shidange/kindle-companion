import AppKit
import SwiftUI

final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class LauncherWindowController: NSWindowController {
    private let panel: LauncherPanel
    private let size = NSSize(width: 46, height: 46)

    init(action: @escaping () -> Void) {
        let panel = LauncherPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        self.panel = panel
        super.init(window: panel)

        let hosting = NSHostingView(
            rootView: LauncherView(
                action: action,
                onDragY: { [weak self] deltaY in
                    self?.moveWindowVertically(by: deltaY)
                }
            )
        )
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        positionFallback()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func show(beside kindleFrame: CGRect?) {
        position(beside: kindleFrame)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    private var customVerticalOffset: CGFloat?

    func position(beside kindleFrame: CGRect?) {
        guard let kindleFrame else {
            positionFallback()
            return
        }

        let screen = KindleWindowLocator.screen(containing: kindleFrame) ?? NSScreen.main
        guard let screen else { return }
        let bounds = screen.frame
        let visible = screen.visibleFrame
        let gap: CGFloat = 12

        let idealX = kindleFrame.maxX + gap
        let maxX = bounds.maxX - size.width - 16
        let overlapsKindle = idealX > maxX
        let x = max(bounds.minX + 12, min(idealX, maxX))

        // When Kindle is full-screen or wide enough that the launcher sits inside
        // the right edge of Kindle, avoid vertical center (midY) where Kindle's
        // next-page (>) button lives; place it in the bottom-right margin instead.
        let defaultY: CGFloat
        if overlapsKindle {
            defaultY = max(kindleFrame.minY, visible.minY) + 68
        } else {
            defaultY = kindleFrame.midY - size.height / 2
        }

        let targetY = defaultY + (customVerticalOffset ?? 0)
        let y = min(
            max(targetY, visible.minY + 16),
            visible.maxY - size.height - 16
        )

        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func positionFallback() {
        guard let screen = NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        panel.setFrameOrigin(
            NSPoint(
                x: visible.maxX - size.width - 16,
                y: visible.minY + 68
            )
        )
    }

    fileprivate func moveWindowVertically(by deltaY: CGFloat) {
        var origin = panel.frame.origin
        if let screen = panel.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.y = min(max(origin.y + deltaY, visible.minY + 16), visible.maxY - size.height - 16)
        } else {
            origin.y += deltaY
        }
        panel.setFrameOrigin(origin)
        customVerticalOffset = (customVerticalOffset ?? 0) + deltaY
    }
}

private struct LauncherView: View {
    let action: () -> Void
    var onDragY: ((CGFloat) -> Void)? = nil
    @State private var hovering = false
    @State private var isDragging = false
    @State private var lastDragLocationY: CGFloat?

    var body: some View {
        ZStack {
            Circle()
                .fill(.regularMaterial)
            Circle()
                .fill(Theme.accent.opacity(hovering ? 0.16 : 0.09))
            Circle()
                .strokeBorder(Color.white.opacity(hovering ? 0.65 : 0.40), lineWidth: 1)

            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.accentText)
                .offset(y: -0.5)
        }
        .frame(width: 46, height: 46)
        .scaleEffect(hovering ? 1.04 : 1.0)
        .contentShape(Circle())
        .onTapGesture {
            if !isDragging {
                action()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    isDragging = true
                    let currentMouseY = NSEvent.mouseLocation.y
                    if let lastY = lastDragLocationY {
                        onDragY?(currentMouseY - lastY)
                    }
                    lastDragLocationY = currentMouseY
                }
                .onEnded { _ in
                    lastDragLocationY = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        isDragging = false
                    }
                }
        )
        .onHover { hovering = $0 }
        .help("点击打开伴读（可上下拖动调整位置）")
        .accessibilityLabel("打开 Kindle 伴读")
    }
}

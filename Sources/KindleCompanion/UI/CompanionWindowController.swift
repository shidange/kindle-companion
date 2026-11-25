import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class CompanionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // Allow the panel to slide partially off the right edge of the screen
        // when auto-tucked in full-screen / wide Kindle mode.
        frameRect
    }
}

@MainActor
final class CompanionWindowController: NSWindowController {
    private let panel: CompanionPanel
    private let model: CompanionModel
    private let preferredSize = NSSize(width: 400, height: 640)
    private let peekWidth: CGFloat = 10
    private(set) var isTuckedToEdge = false
    private var lastMouseInsideTime: TimeInterval = ProcessInfo.processInfo.systemUptime

    init(model: CompanionModel, onClose: @escaping () -> Void) {
        self.model = model
        let panel = CompanionPanel(
            contentRect: NSRect(origin: .zero, size: preferredSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.worksWhenModal = true

        self.panel = panel
        super.init(window: panel)

        let root = CompanionView(model: model, onClose: onClose)
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(origin: .zero, size: preferredSize)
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
        isTuckedToEdge = false
        panel.alphaValue = 1.0
        lastMouseInsideTime = ProcessInfo.processInfo.systemUptime
        position(beside: kindleFrame)
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        isTuckedToEdge = false
        panel.alphaValue = 1.0
        panel.orderOut(nil)
    }

    func handleOutsideClick(at mouse: CGPoint, beside kindleFrame: CGRect?) {
        guard panel.isVisible, !isTuckedToEdge, let kindleFrame else { return }
        guard !panel.frame.insetBy(dx: -8, dy: -8).contains(mouse) else { return }
        guard let screen = KindleWindowLocator.screen(containing: kindleFrame) ?? NSScreen.main else { return }
        let gap: CGFloat = 12
        let expandedX = screen.frame.maxX - preferredSize.width - 12
        let overlaps = (kindleFrame.maxX + gap) > expandedX
        guard overlaps else { return }

        setTucked(true, beside: kindleFrame)
        NSRunningApplication
            .runningApplications(withBundleIdentifier: KindlePageExtractor.bundleIdentifier)
            .first?
            .activate()
    }

    func updateAutoTuck(beside kindleFrame: CGRect?) {
        guard panel.isVisible, let kindleFrame else { return }
        guard let screen = KindleWindowLocator.screen(containing: kindleFrame) ?? NSScreen.main else { return }

        let bounds = screen.frame
        let gap: CGFloat = 12
        let width = preferredSize.width
        let height = min(kindleFrame.height, bounds.height)
        let y = min(max(kindleFrame.minY, bounds.minY), bounds.maxY - height)
        let expandedX = bounds.maxX - width - 12
        let overlaps = (kindleFrame.maxX + gap) > expandedX

        guard overlaps else {
            if isTuckedToEdge {
                setTucked(false, beside: kindleFrame)
            }
            return
        }

        let mouse = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime

        if isTuckedToEdge {
            let triggerRect = NSRect(x: bounds.maxX - 18, y: y, width: 18, height: height)
            if triggerRect.contains(mouse) || model.isStreaming {
                lastMouseInsideTime = now
                setTucked(false, beside: kindleFrame)
            }
        } else {
            let expandedRect = NSRect(x: expandedX, y: y, width: width, height: height)
                .insetBy(dx: -16, dy: -16)
            if expandedRect.contains(mouse)
                || model.isStreaming
                || model.showingSettings {
                lastMouseInsideTime = now
            } else if now - lastMouseInsideTime >= 0.45 {
                setTucked(true, beside: kindleFrame)
            }
        }
    }

    private func setTucked(_ tucked: Bool, beside kindleFrame: CGRect?) {
        guard isTuckedToEdge != tucked else { return }
        isTuckedToEdge = tucked
        position(beside: kindleFrame, animated: true)
        if !tucked {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func position(beside kindleFrame: CGRect?, animated: Bool = false) {
        guard let kindleFrame else {
            positionFallback()
            return
        }

        let screen = KindleWindowLocator.screen(containing: kindleFrame) ?? NSScreen.main
        guard let screen else { return }

        let bounds = screen.frame
        let gap: CGFloat = 12
        let width = preferredSize.width
        let height = min(kindleFrame.height, bounds.height)

        let expandedX = min(
            max(kindleFrame.maxX + gap, bounds.minX + gap),
            bounds.maxX - width - 12
        )
        let overlaps = (kindleFrame.maxX + gap) > (bounds.maxX - width - 12)
        if !overlaps && isTuckedToEdge {
            isTuckedToEdge = false
        }

        let x = (overlaps && isTuckedToEdge)
            ? (bounds.maxX - peekWidth)
            : expandedX
        let y = min(
            max(kindleFrame.minY, bounds.minY),
            bounds.maxY - height
        )

        let frame = NSRect(x: x, y: y, width: width, height: height)
        let targetAlpha: CGFloat = (overlaps && isTuckedToEdge) ? 0.55 : 1.0

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
                panel.animator().alphaValue = targetAlpha
            }
            return
        }

        if abs(panel.alphaValue - targetAlpha) > 0.01 {
            panel.alphaValue = targetAlpha
        }
        let current = panel.frame
        if abs(current.width - width) < 0.5, abs(current.height - height) < 0.5 {
            // During a live window drag only the origin changes. Avoid a full
            // SwiftUI re-layout on every frame — that is what makes following
            // feel buffered.
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            panel.setFrame(frame, display: true)
        }
    }

    private func positionFallback() {
        guard let screen = NSScreen.screens.first else { return }
        let bounds = screen.visibleFrame
        let height = min(preferredSize.height, bounds.height - 24)
        panel.setFrame(
            NSRect(
                x: bounds.maxX - preferredSize.width - 20,
                y: bounds.maxY - height - 20,
                width: preferredSize.width,
                height: height
            ),
            display: true
        )
    }
}

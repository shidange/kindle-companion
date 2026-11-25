import AppKit
import CoreGraphics

enum KindleWindowLocator {
    private static let minWindowWidth: CGFloat = 520
    private static let minWindowHeight: CGFloat = 520
    private static let minWindowArea: CGFloat = 300_000
    nonisolated(unsafe) private static var cachedWindowID: CGWindowID = kCGNullWindowID

    private static func isReadingSized(_ rect: CGRect) -> Bool {
        rect.width >= minWindowWidth
            && rect.height >= minWindowHeight
            && rect.width * rect.height >= minWindowArea
    }

    static func currentFrame(preferWindowServer: Bool = true) -> CGRect? {
        // WindowServer gives us the live frame while another app is dragging
        // without blocking on cross-process AX IPC into Kindle's main thread.
        if preferWindowServer, let frame = windowServerFrame() {
            return frame
        }
        guard !isMinimizedOrHidden() else { return nil }
        if AXIsProcessTrusted(), let axFrame = axWindowFrame() {
            return axFrame
        }
        return nil
    }

    private static func axWindowFrame() -> CGRect? {
        guard let app = NSRunningApplication
            .runningApplications(withBundleIdentifier: KindlePageExtractor.bundleIdentifier)
            .first else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var best: CGRect?

        if let windowsValue = attribute(appElement, kAXWindowsAttribute as CFString),
           let windows = windowsValue as? [AXUIElement] {
            for window in windows {
                if isAXWindowMinimized(window) {
                    continue
                }
                guard let frame = axFrame(of: window),
                      isReadingSized(frame) else {
                    continue
                }
                if best == nil || frame.width * frame.height > best!.width * best!.height {
                    best = frame
                }
            }
        }

        return best.map(toCocoa)
    }

    private static func axFrame(of window: AXUIElement) -> CGRect? {
        guard let positionValue = attribute(window, kAXPositionAttribute as CFString),
              let sizeValue = attribute(window, kAXSizeAttribute as CFString) else {
            return nil
        }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else {
            return nil
        }

        return CGRect(origin: position, size: size)
    }

    private static func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success else {
            return nil
        }
        return value
    }

    private static func isAXWindowMinimized(_ window: AXUIElement) -> Bool {
        if let value = attribute(window, kAXMinimizedAttribute as CFString) {
            if let number = value as? NSNumber {
                return number.boolValue
            }
            if let bool = value as? Bool {
                return bool
            }
        }
        return false
    }

    private static func windowServerFrame() -> CGRect? {
        if cachedWindowID != kCGNullWindowID,
           let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], cachedWindowID) as? [[String: Any]],
           let window = list.first,
           (window[kCGWindowIsOnscreen as String] as? Bool) == true,
           let layer = window[kCGWindowLayer as String] as? Int,
           layer == 0,
           let boundsDictionary = window[kCGWindowBounds as String] as? NSDictionary,
           let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
           isReadingSized(bounds) {
            return toCocoa(bounds)
        }

        let kindlePIDs = Set(
            NSRunningApplication
                .runningApplications(withBundleIdentifier: KindlePageExtractor.bundleIdentifier)
                .map(\.processIdentifier)
        )
        guard !kindlePIDs.isEmpty else {
            cachedWindowID = kCGNullWindowID
            return nil
        }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        var best: CGRect?
        var bestID: CGWindowID = kCGNullWindowID
        for window in list {
            guard
                let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                kindlePIDs.contains(pid),
                let layer = window[kCGWindowLayer as String] as? Int,
                layer == 0,
                let boundsDictionary = window[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
                isReadingSized(bounds)
            else {
                continue
            }

            if best == nil || bounds.width * bounds.height > best!.width * best!.height {
                best = bounds
                if let id = window[kCGWindowNumber as String] as? CGWindowID {
                    bestID = id
                }
            }
        }

        cachedWindowID = bestID
        guard let best else { return nil }
        return toCocoa(best)
    }

    static func isMinimizedOrHidden() -> Bool {
        guard let app = NSRunningApplication
            .runningApplications(withBundleIdentifier: KindlePageExtractor.bundleIdentifier)
            .first else {
            return true
        }
        if app.isHidden {
            return true
        }

        // This catches the case where the AX tree still exposes a minimized
        // window as a normal window. If no reading-sized window is on screen,
        // the companion should not remain visible.
        if windowServerMinimizedFallback() {
            return true
        }

        guard AXIsProcessTrusted() else {
            return false
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        guard let windowsValue = attribute(appElement, kAXWindowsAttribute as CFString),
              let windows = windowsValue as? [AXUIElement] else {
            return false
        }

        var hasUnminimizedReadingWindow = false
        for window in windows {
            guard let frame = axFrame(of: window),
                  isReadingSized(frame) else {
                continue
            }
            if !isAXWindowMinimized(window) {
                hasUnminimizedReadingWindow = true
                break
            }
        }

        return !hasUnminimizedReadingWindow
    }

    private static func windowServerMinimizedFallback() -> Bool {
        let kindlePIDs = Set(
            NSRunningApplication
                .runningApplications(withBundleIdentifier: KindlePageExtractor.bundleIdentifier)
                .map(\.processIdentifier)
        )
        guard !kindlePIDs.isEmpty else { return true }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for window in list {
            guard
                let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                kindlePIDs.contains(pid),
                let layer = window[kCGWindowLayer as String] as? Int,
                layer == 0,
                let boundsDictionary = window[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
                isReadingSized(bounds)
            else {
                continue
            }
            return false
        }
        return true
    }

    static func screen(containing rect: CGRect) -> NSScreen? {
        NSScreen.screens.first(where: { $0.frame.intersects(rect) }) ?? NSScreen.main
    }

    private static func toCocoa(_ frame: CGRect) -> CGRect {
        // CGWindow bounds use the primary display's top-left origin.
        // NSScreen uses Cocoa's bottom-left global origin.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
        return CGRect(
            x: frame.minX,
            y: primaryHeight - frame.maxY,
            width: frame.width,
            height: frame.height
        )
    }
}

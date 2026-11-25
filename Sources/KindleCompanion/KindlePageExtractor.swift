import AppKit
import ApplicationServices

struct ExtractionResult {
    let state: ExtractionState
    let text: String
    let appName: String?
}

enum KindlePageExtractor {
    static let bundleIdentifier = "com.amazon.Lassen"

    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAccessibilityPermission() -> Bool {
        let options = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    static func extract() -> ExtractionResult {
        guard isTrusted else {
            return ExtractionResult(state: .permissionMissing, text: "", appName: nil)
        }

        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else {
            return ExtractionResult(state: .kindleNotRunning, text: "", appName: nil)
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var bestText = ""
        var visited = 0

        if let windows = attribute(appElement, kAXWindowsAttribute as CFString) as? [AXUIElement], !windows.isEmpty {
            for window in windows {
                findBestText(in: window, depth: 0, visited: &visited, best: &bestText)
            }
        } else {
            findBestText(in: appElement, depth: 0, visited: &visited, best: &bestText)
        }

        let cleaned = clean(bestText)
        guard cleaned.count >= 80 else {
            return ExtractionResult(state: .noReadingPage, text: "", appName: app.localizedName)
        }

        return ExtractionResult(state: .ok, text: cleaned, appName: app.localizedName)
    }

    private static func findBestText(
        in element: AXUIElement,
        depth: Int,
        visited: inout Int,
        best: inout String
    ) {
        guard depth < 40, visited < 5_000 else { return }
        visited += 1

        let role = stringAttribute(element, kAXRoleAttribute as CFString) ?? ""
        if let value = stringAttribute(element, kAXValueAttribute as CFString),
           value.count > best.count,
           isReadableRole(role),
           value.filter({ $0.isLetter }).count >= 80 {
            best = value
        }

        for child in children(of: element) {
            findBestText(in: child, depth: depth + 1, visited: &visited, best: &best)
        }
    }

    private static func isReadableRole(_ role: String) -> Bool {
        switch role {
        case "AXGenericElement", "AXStaticText", "AXTextArea", "AXWebArea":
            return true
        default:
            return false
        }
    }

    private static func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success else {
            return nil
        }
        return value
    }

    private static func stringAttribute(_ element: AXUIElement, _ name: CFString) -> String? {
        attribute(element, name) as? String
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        guard let value = attribute(element, kAXChildrenAttribute as CFString),
              let array = value as? [AXUIElement] else {
            return []
        }
        return array
    }

    static func clean(_ raw: String) -> String {
        var text = raw
        text = text.replacingOccurrences(of: "链接", with: " ")
        text = text.replacingOccurrences(of: "\u{00a0}", with: " ")
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\s+([,.;:!?，。；：！？])", with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: "([,.;:!?，。；：！？])(?=\\S)", with: "$1 ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

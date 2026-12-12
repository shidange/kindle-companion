import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: CompanionModel!
    private var launcher: LauncherWindowController!
    private var panel: CompanionWindowController!
    private var statusItem: NSStatusItem!
    private var workspaceObserver: NSObjectProtocol?
    private var activeSpaceObserver: NSObjectProtocol?
    private var resignActiveObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var kindleTerminateObserver: NSObjectProtocol?
    private var kindleLaunchObserver: NSObjectProtocol?
    private var layoutTimer: DispatchSourceTimer?
    private var lastKindleFrame: CGRect?
    private var kindlePresenceTimer: Timer?
    private var lastKindleRunning: Bool?
    private var hideObserver: NSObjectProtocol?
    private var unhideObserver: NSObjectProtocol?
    private var globalDragMonitor: Any?
    private var localDragMonitor: Any?
    private var activityToken: NSObjectProtocol?
    private var axObserver: AXObserver?
    private var axLayoutScheduled = false
    private var kindleWasHidden = false
    private var panelWasVisibleBeforeKindleHidden = false
    private var panelWasVisibleBeforeDeactivate = false
    private var dragStartMouse: CGPoint?
    private var dragStartKindleFrame: CGRect?
    private var dragAnchorOffset: CGPoint?
    private var isDraggingKindleWindow = false
    private var lastDragEventTime: TimeInterval = 0
    private var dragVelocityLead: CGPoint = .zero
    private var lastPasteboardChangeCount: Int = NSPasteboard.general.changeCount
    private var lastFrontmostBundleID: String? = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    private weak var stripClipboardMenuItem: NSMenuItem?

    private static let autoStripClipboardKey = "autoStripKindleClipboardCitation"
    private var autoStripClipboardEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: Self.autoStripClipboardKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: Self.autoStripClipboardKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.autoStripClipboardKey)
            stripClipboardMenuItem?.state = newValue ? .on : .off
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical],
            reason: "Keep the reading companion aligned with the Kindle window"
        )
        buildMainMenu()

        model = CompanionModel(settings: SettingsStore())
        launcher = LauncherWindowController { [weak self] in
            self?.showPanel()
        }
        panel = CompanionWindowController(model: model) { [weak self] in
            self?.hidePanel()
        }
        model.onStateChanged = { [weak self] state in
            guard let self else { return }
            switch state {
            case .noReadingPage:
                if KindleWindowLocator.isMinimizedOrHidden() {
                    self.checkKindleMinimized()
                    return
                }
                self.launcher.hide()
                self.panel.hide()
            case .kindleNotRunning:
                self.launcher.hide()
                self.panel.hide()
            case .ok, .permissionMissing:
                self.updateLauncherVisibility()
            }
        }

        setupStatusItem()
        model.start()
        startLayoutTracking()
        startKindlePresenceTracking()
        startDragTracking()

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.sanitizeKindlePasteboardIfNeeded()
                self?.lastFrontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                self?.updateLauncherVisibility()
                self?.checkKindleMinimized()
            }
        }

        activeSpaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.checkKindleMinimized()
                self?.updateLauncherVisibility()
            }
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateLauncherVisibility()
            }
        }

        kindleTerminateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == KindlePageExtractor.bundleIdentifier else {
                return
            }
            Task { @MainActor in
                self?.kindleDidQuit()
            }
        }

        kindleLaunchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == KindlePageExtractor.bundleIdentifier else {
                return
            }
            Task { @MainActor in
                self?.kindleDidLaunch()
            }
        }

        hideObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didHideApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == KindlePageExtractor.bundleIdentifier else {
                return
            }
            Task { @MainActor in
                self?.checkKindleMinimized()
            }
        }

        unhideObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didUnhideApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == KindlePageExtractor.bundleIdentifier else {
                return
            }
            Task { @MainActor in
                self?.checkKindleMinimized()
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.layoutWindows(force: true)
            }
        }

        updateLauncherVisibility()

        if ProcessInfo.processInfo.environment["KINDLE_COMPANION_DEMO"] == "1" {
            showPanel()
            if ProcessInfo.processInfo.environment["KINDLE_COMPANION_SHOW_SETTINGS"] == "1" {
                model.openSettings()
            }
            if ProcessInfo.processInfo.environment["KINDLE_COMPANION_AUTORUN"] == "1" {
                model.run(.summarize)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        layoutTimer?.cancel()
        kindlePresenceTimer?.invalidate()
        if let globalDragMonitor {
            NSEvent.removeMonitor(globalDragMonitor)
        }
        if let localDragMonitor {
            NSEvent.removeMonitor(localDragMonitor)
        }
        if let hideObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(hideObserver)
        }
        if let unhideObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(unhideObserver)
        }
        if let activityToken {
            ProcessInfo.processInfo.endActivity(activityToken)
        }
        if let axObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(axObserver),
                .commonModes
            )
        }
        model.stop()
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
        if let activeSpaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activeSpaceObserver)
        }
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let kindleTerminateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(kindleTerminateObserver)
        }
        if let kindleLaunchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(kindleLaunchObserver)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "伴读")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let about = NSMenuItem(
            title: "关于伴读",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        about.target = NSApp
        appMenu.addItem(about)
        appMenu.addItem(.separator())

        let settings = NSMenuItem(
            title: "设置…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())

        let hide = NSMenuItem(
            title: "隐藏伴读",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        hide.target = NSApp
        appMenu.addItem(hide)

        let quit = NSMenuItem(
            title: "退出伴读",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApp
        appMenu.addItem(quit)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        NSApp.mainMenu = mainMenu
    }

    private func kindleDidQuit() {
        lastKindleRunning = false
        kindleWasHidden = false
        panelWasVisibleBeforeKindleHidden = false
        panelWasVisibleBeforeDeactivate = false
        lastKindleFrame = nil
        launcher.hide()
        panel.hide()
        model.pauseMonitoring()
        removeStatusItem()
        if let axObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(axObserver),
                .commonModes
            )
            self.axObserver = nil
        }
    }

    private func kindleDidLaunch() {
        lastKindleRunning = true
        kindleWasHidden = KindleWindowLocator.isMinimizedOrHidden()
        attachAXObserver(to: nil)
        model.resumeMonitoring()
        setupStatusItem()
        layoutWindows(force: true)
        updateLauncherVisibility()
    }

    private func removeStatusItem() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
    }

    private static let statusItemAutosaveName = "KindleCompanionStatusItem"

    private func setupStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = Self.statusItemAutosaveName
        if let button = item.button {
            button.image = Self.makeStatusBarIcon()
            button.toolTip = "Kindle 伴读"
        }

        let menu = NSMenu()
        menu.addItem(menuItem(title: "打开伴读", action: #selector(togglePanel)))
        menu.addItem(menuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(menuItem(title: "授予辅助功能权限", action: #selector(requestPermission)))
        menu.addItem(menuItem(title: "清空阅读上下文", action: #selector(clearContext)))
        let stripItem = menuItem(
            title: "自动去除 Kindle 复制尾巴",
            action: #selector(toggleAutoStripClipboard)
        )
        stripItem.state = autoStripClipboardEnabled ? .on : .off
        menu.addItem(stripItem)
        stripClipboardMenuItem = stripItem
        menu.addItem(.separator())
        menu.addItem(menuItem(title: "退出伴读", action: #selector(quit), keyEquivalent: "q"))
        item.menu = menu

        statusItem = item
    }

    private static func makeStatusBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Open book outline (left & right pages)
            let book = NSBezierPath()
            book.lineWidth = 1.45
            book.lineCapStyle = .round
            book.lineJoinStyle = .round

            // Left page
            book.move(to: NSPoint(x: 8.2, y: 3.3))
            book.curve(
                to: NSPoint(x: 2.0, y: 4.3),
                controlPoint1: NSPoint(x: 6.2, y: 4.2),
                controlPoint2: NSPoint(x: 3.8, y: 4.4)
            )
            book.line(to: NSPoint(x: 2.0, y: 12.1))
            book.curve(
                to: NSPoint(x: 8.2, y: 10.9),
                controlPoint1: NSPoint(x: 4.0, y: 12.2),
                controlPoint2: NSPoint(x: 6.4, y: 11.8)
            )

            // Right page
            book.curve(
                to: NSPoint(x: 14.4, y: 12.1),
                controlPoint1: NSPoint(x: 10.0, y: 11.8),
                controlPoint2: NSPoint(x: 12.4, y: 12.2)
            )
            book.line(to: NSPoint(x: 14.4, y: 4.3))
            book.curve(
                to: NSPoint(x: 8.2, y: 3.3),
                controlPoint1: NSPoint(x: 12.6, y: 4.4),
                controlPoint2: NSPoint(x: 10.2, y: 4.2)
            )

            // Center spine
            book.move(to: NSPoint(x: 8.2, y: 3.3))
            book.line(to: NSPoint(x: 8.2, y: 10.9))
            book.stroke()

            // Subtle reading line on left page
            let line = NSBezierPath()
            line.lineWidth = 1.15
            line.lineCapStyle = .round
            line.move(to: NSPoint(x: 3.9, y: 8.8))
            line.line(to: NSPoint(x: 6.4, y: 8.5))
            line.move(to: NSPoint(x: 3.9, y: 6.6))
            line.line(to: NSPoint(x: 6.4, y: 6.3))
            line.stroke()

            // 4-point AI sparkle above the top-right page
            let cx: CGFloat = 14.1
            let cy: CGFloat = 14.3
            let rOuter: CGFloat = 3.1
            let rInner: CGFloat = 0.95
            let sparkle = NSBezierPath()
            sparkle.move(to: NSPoint(x: cx, y: cy + rOuter))
            sparkle.curve(
                to: NSPoint(x: cx + rOuter, y: cy),
                controlPoint1: NSPoint(x: cx + rInner * 0.4, y: cy + rInner),
                controlPoint2: NSPoint(x: cx + rInner, y: cy + rInner * 0.4)
            )
            sparkle.curve(
                to: NSPoint(x: cx, y: cy - rOuter),
                controlPoint1: NSPoint(x: cx + rInner, y: cy - rInner * 0.4),
                controlPoint2: NSPoint(x: cx + rInner * 0.4, y: cy - rInner)
            )
            sparkle.curve(
                to: NSPoint(x: cx - rOuter, y: cy),
                controlPoint1: NSPoint(x: cx - rInner * 0.4, y: cy - rInner),
                controlPoint2: NSPoint(x: cx - rInner, y: cy - rInner * 0.4)
            )
            sparkle.curve(
                to: NSPoint(x: cx, y: cy + rOuter),
                controlPoint1: NSPoint(x: cx - rInner, y: cy + rInner * 0.4),
                controlPoint2: NSPoint(x: cx - rInner * 0.4, y: cy + rInner)
            )
            sparkle.close()
            sparkle.fill()

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "伴读"
        return image
    }

    private func menuItem(
        title: String,
        action: Selector,
        keyEquivalent: String = ""
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    private var isKindleOrCompanionActive: Bool {
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return frontmost == KindlePageExtractor.bundleIdentifier
            || frontmost == Bundle.main.bundleIdentifier
    }

    private func updateLauncherVisibility() {
        if KindleWindowLocator.isMinimizedOrHidden() {
            if panel.isVisible {
                panelWasVisibleBeforeKindleHidden = true
                panel.hide()
            }
            launcher.hide()
            return
        }

        if !isKindleOrCompanionActive {
            if panel.isVisible {
                panelWasVisibleBeforeDeactivate = true
                panel.hide()
            }
            launcher.hide()
            return
        }

        if panel.isVisible {
            launcher.hide()
            return
        }

        if panelWasVisibleBeforeDeactivate {
            panelWasVisibleBeforeDeactivate = false
            launcher.hide()
            panel.show(beside: KindleWindowLocator.currentFrame())
            return
        }

        launcher.show(beside: KindleWindowLocator.currentFrame())
    }

    private func startKindlePresenceTracking() {
        lastKindleRunning = isKindleRunning
        kindleWasHidden = isKindleRunning ? KindleWindowLocator.isMinimizedOrHidden() : false
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkKindlePresence()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        kindlePresenceTimer = timer
    }

    private var isKindleRunning: Bool {
        !NSRunningApplication
            .runningApplications(withBundleIdentifier: KindlePageExtractor.bundleIdentifier)
            .isEmpty
    }

    private func checkKindlePresence() {
        sanitizeKindlePasteboardIfNeeded()
        lastFrontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let running = isKindleRunning
        if !running {
            if lastKindleRunning != false || launcher.isVisible || panel.isVisible || statusItem != nil {
                kindleDidQuit()
            }
            return
        }

        if lastKindleRunning != true {
            kindleDidLaunch()
        }
        if axObserver == nil, AXIsProcessTrusted() {
            startKindleAXObserver()
        }
        checkKindleMinimized()
    }

    private func checkKindleMinimized() {
        guard isKindleRunning else { return }
        let hidden = KindleWindowLocator.isMinimizedOrHidden()
        if hidden {
            if !kindleWasHidden {
                panelWasVisibleBeforeKindleHidden = panel.isVisible || panelWasVisibleBeforeDeactivate
                kindleWasHidden = true
            } else if panel.isVisible {
                panelWasVisibleBeforeKindleHidden = true
            }
            if launcher.isVisible { launcher.hide() }
            if panel.isVisible { panel.hide() }
            return
        }

        guard kindleWasHidden else {
            updateLauncherVisibility()
            return
        }
        kindleWasHidden = false

        setupStatusItem()
        if !isKindleOrCompanionActive {
            if panelWasVisibleBeforeKindleHidden {
                panelWasVisibleBeforeDeactivate = true
                panelWasVisibleBeforeKindleHidden = false
            }
            updateLauncherVisibility()
        } else if panelWasVisibleBeforeKindleHidden {
            panelWasVisibleBeforeKindleHidden = false
            panelWasVisibleBeforeDeactivate = false
            showPanel()
        } else {
            updateLauncherVisibility()
        }
        model.refreshPage()
    }

    private func startKindleAXObserver() {
        attachAXObserver(to: nil)
    }

    private func attachAXObserver(to pid: pid_t?) {
        guard let app = NSRunningApplication
            .runningApplications(withBundleIdentifier: KindlePageExtractor.bundleIdentifier)
            .first else {
            return
        }
        if let axObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(axObserver),
                .commonModes
            )
            self.axObserver = nil
        }

        var observer: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let delegate = Unmanaged<AppDelegate>
                .fromOpaque(refcon)
                .takeUnretainedValue()
            let name = String(describing: notification)
            let isMinimize = name.contains("Miniaturized") || name.contains("Deminiaturized")
            Task { @MainActor in
                if isMinimize {
                    delegate.checkKindleMinimized()
                    return
                }
                guard !delegate.axLayoutScheduled else { return }
                delegate.axLayoutScheduled = true
                delegate.layoutWindows(force: true)
                delegate.axLayoutScheduled = false
            }
        }
        guard AXObserverCreate(app.processIdentifier, callback, &observer) == .success,
              let observer else {
            return
        }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(observer, appElement, kAXWindowMovedNotification as CFString, refcon)
        AXObserverAddNotification(observer, appElement, kAXWindowResizedNotification as CFString, refcon)
        AXObserverAddNotification(observer, appElement, kAXWindowMiniaturizedNotification as CFString, refcon)
        AXObserverAddNotification(observer, appElement, kAXWindowDeminiaturizedNotification as CFString, refcon)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        axObserver = observer
    }

    private func startDragTracking() {
        globalDragMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouseEvent(event)
            }
        }

        localDragMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            self?.handleMouseEvent(event)
            return event
        }
    }

    private func handleMouseEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            let mouse = NSEvent.mouseLocation
            dragStartMouse = mouse
            dragStartKindleFrame = KindleWindowLocator.currentFrame(preferWindowServer: true)
            panel.handleOutsideClick(at: mouse, beside: dragStartKindleFrame)
            if let startFrame = dragStartKindleFrame,
               startFrame.insetBy(dx: -8, dy: -8).contains(mouse) {
                dragAnchorOffset = CGPoint(
                    x: startFrame.origin.x - mouse.x,
                    y: startFrame.origin.y - mouse.y
                )
            } else {
                dragAnchorOffset = nil
            }
            isDraggingKindleWindow = false
            dragVelocityLead = .zero

        case .leftMouseDragged:
            if !isDraggingKindleWindow {
                guard let startFrame = dragStartKindleFrame,
                      let startMouse = dragStartMouse,
                      dragAnchorOffset != nil else {
                    layoutWindows(force: true)
                    return
                }
                let mouse = NSEvent.mouseLocation
                let inTitlebar = mouse.y >= startFrame.maxY - 56
                    && mouse.y <= startFrame.maxY + 4
                    && mouse.x >= startFrame.minX + 76
                    && mouse.x <= startFrame.maxX - 16
                if inTitlebar && hypot(mouse.x - startMouse.x, mouse.y - startMouse.y) >= 1.0 {
                    isDraggingKindleWindow = true
                } else if let liveFrame = KindleWindowLocator.currentFrame(preferWindowServer: true) {
                    let moved = hypot(
                        liveFrame.origin.x - startFrame.origin.x,
                        liveFrame.origin.y - startFrame.origin.y
                    ) >= 1.0
                    let sameSize = abs(liveFrame.width - startFrame.width) < 1.5
                        && abs(liveFrame.height - startFrame.height) < 1.5
                    if moved && sameSize {
                        isDraggingKindleWindow = true
                    } else if !sameSize {
                        dragAnchorOffset = nil
                        layoutWindows(force: true)
                        return
                    } else {
                        return
                    }
                } else {
                    return
                }
            }

            lastDragEventTime = ProcessInfo.processInfo.systemUptime
            dragVelocityLead = CGPoint(
                x: event.deltaX * 0.85,
                y: -event.deltaY * 0.85
            )
            layoutWindows(force: true)

        case .leftMouseUp:
            isDraggingKindleWindow = false
            dragStartMouse = nil
            dragStartKindleFrame = nil
            dragAnchorOffset = nil
            dragVelocityLead = .zero
            layoutWindows(force: true)
            checkKindleMinimized()

        default:
            break
        }
    }

    private func predictedKindleDragFrame() -> CGRect? {
        guard isDraggingKindleWindow,
              let startFrame = dragStartKindleFrame,
              let offset = dragAnchorOffset else {
            return nil
        }
        if (NSEvent.pressedMouseButtons & 1) == 0 {
            isDraggingKindleWindow = false
            dragVelocityLead = .zero
            return nil
        }
        let now = ProcessInfo.processInfo.systemUptime
        let dt = now - lastDragEventTime
        let leadScale = max(0, 1.0 - dt / 0.024)
        let mouse = NSEvent.mouseLocation
        let x = round(mouse.x + offset.x + dragVelocityLead.x * leadScale)
        var y = round(mouse.y + offset.y + dragVelocityLead.y * leadScale)
        if let screen = KindleWindowLocator.screen(containing: startFrame) ?? NSScreen.main {
            y = min(y, screen.visibleFrame.maxY - startFrame.height)
        }
        return CGRect(x: x, y: y, width: startFrame.width, height: startFrame.height)
    }

    private func startLayoutTracking() {
        layoutTimer?.cancel()
        let fps = max(NSScreen.main?.maximumFramesPerSecond ?? 120, 60)
        let intervalNs = max(1_000_000_000 / fps, 8_333_333)
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(
            deadline: .now(),
            repeating: .nanoseconds(intervalNs),
            leeway: .nanoseconds(0)
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.layoutWindows()
            }
        }
        source.resume()
        layoutTimer = source
    }

    private func layoutWindows(force: Bool = false) {
        guard launcher.isVisible || panel.isVisible else {
            lastKindleFrame = nil
            return
        }
        if !isKindleOrCompanionActive {
            updateLauncherVisibility()
            lastKindleFrame = nil
            return
        }
        let frame: CGRect
        if let predicted = predictedKindleDragFrame() {
            frame = predicted
        } else if let current = KindleWindowLocator.currentFrame(preferWindowServer: true) {
            frame = current
        } else {
            checkKindleMinimized()
            lastKindleFrame = nil
            return
        }
        if panel.isVisible {
            panel.updateAutoTuck(beside: frame)
        }
        if !force, let lastKindleFrame, lastKindleFrame.equalTo(frame) {
            return
        }

        lastKindleFrame = frame
        if launcher.isVisible {
            launcher.position(beside: frame)
        }
        if panel.isVisible {
            panel.position(beside: frame)
        }
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    @objc private func showPanel() {
        panelWasVisibleBeforeDeactivate = false
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier != KindlePageExtractor.bundleIdentifier {
            NSRunningApplication
                .runningApplications(withBundleIdentifier: KindlePageExtractor.bundleIdentifier)
                .first?
                .activate()
        }
        launcher.hide()
        panel.show(beside: KindleWindowLocator.currentFrame())
        NSApp.activate(ignoringOtherApps: true)
        panel.window?.makeKey()
    }

    @objc private func hidePanel() {
        panelWasVisibleBeforeDeactivate = false
        panel.hide()
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier {
            NSRunningApplication
                .runningApplications(withBundleIdentifier: KindlePageExtractor.bundleIdentifier)
                .first?
                .activate()
        }
        updateLauncherVisibility()
    }

    @objc private func openSettings() {
        showPanel()
        model.openSettings()
    }

    @objc private func requestPermission() {
        model.requestAccessibilityPermission()
    }

    private func sanitizeKindlePasteboardIfNeeded() {
        let pasteboard = NSPasteboard.general
        let currentChangeCount = pasteboard.changeCount
        guard currentChangeCount != lastPasteboardChangeCount else { return }
        lastPasteboardChangeCount = currentChangeCount

        guard autoStripClipboardEnabled else { return }
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let fromKindle = frontmost == KindlePageExtractor.bundleIdentifier
            || lastFrontmostBundleID == KindlePageExtractor.bundleIdentifier
        guard fromKindle else { return }

        guard let raw = pasteboard.string(forType: .string), !raw.isEmpty else { return }
        let cleaned = CompanionModel.stripKindleCitation(raw)
        guard cleaned != raw else { return }

        pasteboard.clearContents()
        pasteboard.setString(cleaned, forType: .string)
        lastPasteboardChangeCount = pasteboard.changeCount
    }

    @objc private func toggleAutoStripClipboard() {
        autoStripClipboardEnabled.toggle()
    }

    @objc private func clearContext() {
        model.clearContext()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

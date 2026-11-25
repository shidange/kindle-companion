import Foundation

@MainActor
final class PageMonitor {
    private var timer: Timer?
    private var lastState: ExtractionState?
    private var lastText = ""

    var onUpdate: ((KindleSnapshot) -> Void)?

    func start() {
        guard timer == nil else { return }
        refresh()

        let timer = Timer(timeInterval: 0.9, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        if lastState != nil && KindleWindowLocator.isMinimizedOrHidden() {
            return
        }
        let result = KindlePageExtractor.extract()
        let snapshot = KindleSnapshot(
            state: result.state,
            text: result.text,
            capturedAt: Date()
        )

        guard snapshot.state != lastState || snapshot.text != lastText else {
            return
        }

        lastState = snapshot.state
        lastText = snapshot.text
        onUpdate?(snapshot)
    }

    deinit {
        timer?.invalidate()
    }
}

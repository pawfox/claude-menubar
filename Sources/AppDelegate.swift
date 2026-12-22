import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let activeInterval: TimeInterval = 300
    private let idleInterval: TimeInterval = 1200
    private let menuStaleness: TimeInterval = 60
    private let wakeDelay: TimeInterval = 10

    private let fetcher = UsageFetcher()
    private let menu = NSMenu()
    private lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var remainingFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter
    }()

    private var timer: Timer?
    private var interval: TimeInterval = 300
    private var windows: [UsageWindow] = []
    private var lastUpdate: Date?
    private var lastError: String?
    private var isRefreshing = false
    private var isAsleep = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        updateButton()

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(pause), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector: #selector(resume), name: name, object: nil)
        }

        refresh()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if Date().timeIntervalSince(lastUpdate ?? .distantPast) > menuStaleness {
            refresh()
        }
        rebuildMenu()
    }

    @objc private func pause() {
        isAsleep = true
        timer?.invalidate()
        timer = nil
    }

    @objc private func resume() {
        guard isAsleep else { return }
        isAsleep = false
        interval = activeInterval
        updateButton()
        let age = Date().timeIntervalSince(lastUpdate ?? .distantPast)
        schedule(after: max(wakeDelay, activeInterval - age))
    }

    @objc private func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        timer?.invalidate()
        timer = nil
        fetcher.fetch { [weak self] result in
            self?.apply(result)
        }
    }

    private func apply(_ result: Result<[UsageWindow], Error>) {
        isRefreshing = false
        let previous = windows.map(\.percent)

        switch result {
        case .success(let updated):
            windows = updated
            lastUpdate = Date()
            lastError = nil
            let changed = updated.map(\.percent) != previous
            interval = changed ? activeInterval : min(interval * 2, idleInterval)
        case .failure(let error):
            lastError = error.localizedDescription
            interval = activeInterval
        }

        updateButton()
        rebuildMenu()
        if !isAsleep {
            schedule(after: nextDelay())
        }
    }

    private func nextDelay() -> TimeInterval {
        let untilReset = windows
            .compactMap { $0.resetDate?.timeIntervalSinceNow }
            .filter { $0 > 0 }
            .min()
        guard let untilReset else { return interval }
        return min(interval, untilReset + 5)
    }

    private func schedule(after delay: TimeInterval) {
        timer?.invalidate()
        let next = Timer(timeInterval: delay, target: self, selector: #selector(refresh), userInfo: nil, repeats: false)
        next.tolerance = delay * 0.1
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        let session = windows.first { $0.isSession && $0.isCurrent(at: Date()) }
        let percent = session?.percent ?? 0
        let title = session.map { "\(Int($0.percent.rounded()))%" } ?? "–"
        let image = NSImage(systemSymbolName: gaugeSymbol(for: percent), accessibilityDescription: "Claude usage")
        image?.isTemplate = true
        button.image = image
        button.title = title
        button.toolTip = session.map { "Claude session: \(describe($0))" } ?? "Claude session usage unavailable"
    }

    private func gaugeSymbol(for percent: Double) -> String {
        let level: Int
        switch percent {
        case ..<17: level = 0
        case ..<42: level = 33
        case ..<59: level = 50
        case ..<84: level = 67
        default: level = 100
        }
        return "gauge.with.dots.needle.\(level)percent"
    }

    private func describe(_ window: UsageWindow) -> String {
        let used = "\(Int(window.percent.rounded()))% used"
        guard let date = window.resetDate else {
            return window.resetText.map { "\(used), resets \($0)" } ?? used
        }
        let isToday = Calendar.current.isDateInToday(date)
        let time = isToday
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return "\(used), resets \(time)"
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        let now = Date()

        for window in windows {
            menu.addItem(.sectionHeader(title: window.name))
            guard window.isCurrent(at: now) else {
                addText("Reset, waiting for new numbers")
                continue
            }
            addText(describe(window))
            if let date = window.resetDate, let remaining = remainingFormatter.string(from: now, to: date) {
                addText("\(remaining) left")
            }
        }

        if windows.isEmpty && lastError == nil {
            addText("Loading usage…")
        }
        if let lastError {
            addText("Couldn't update: \(lastError)")
        }

        menu.addItem(.separator())
        if let lastUpdate {
            menu.addItem(.sectionHeader(title: "Updated \(lastUpdate.formatted(date: .omitted, time: .shortened))"))
        }
        addAction(isRefreshing ? "Refreshing…" : "Refresh Now", #selector(refresh), key: "r").isEnabled = !isRefreshing
        addAction("Open at Login", #selector(toggleLoginItem)).state =
            SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        addAction("Quit", #selector(quit), key: "q")
    }

    private func addText(_ text: String) {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(
            string: text,
            attributes: [.foregroundColor: NSColor.labelColor, .font: NSFont.menuFont(ofSize: 0)]
        )
        menu.addItem(item)
    }

    @discardableResult
    private func addAction(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}

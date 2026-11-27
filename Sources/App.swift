import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var removalMonitor: AppRemovalMonitor?
    private let locator = DockLocator()
    private let dockQueue = DispatchQueue(label: "trashfly.dock", qos: .userInitiated)
    private let finderQueue = DispatchQueue(label: "trashfly.finder", qos: .utility)
    private let swarm = Swarm()
    private let menu = NSMenu()
    private let summary = NSMenuItem()
    private let access = NSMenuItem()
    private let automation = NSMenuItem()
    private let pause = NSMenuItem()
    private var status: NSStatusItem!
    private var clock: Timer?
    private var reading: TrashReading?
    private var trusted = false
    private var paused = false
    private var finderBusy = false
    private var dockBusy = false
    private var askFinder = true
    private var nextCount: TimeInterval = 0
    private var nextTrust: TimeInterval = 0
    private var epoch = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let installedAt = Bundle.main.bundleURL
        removalMonitor = AppRemovalMonitor(bundleURL: installedAt) {
            NSWorkspace.shared.noteFileSystemChanged(installedAt.deletingLastPathComponent().path)
            NSApp.terminate(nil)
        }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { _ in
            FlyArt.draw(at: CGPoint(x: 9, y: 9), pixel: 1.25, wings: true, facingRight: true, template: true)
            return true
        }
        icon.isTemplate = true
        status.button?.image = icon
        status.button?.setAccessibilityLabel("trashfly")
        status.menu = menu
        menu.delegate = self
        menu.autoenablesItems = false
        summary.isEnabled = false
        menu.addItem(summary)
        add(access, title: "允许定位废纸篓…", action: #selector(openAccessibility))
        add(automation, title: "允许查询 Finder…", action: #selector(openAutomation))
        menu.addItem(.separator())
        add(pause, title: "暂停苍蝇", action: #selector(togglePause))
        let quit = NSMenuItem(title: "退出 trashfly", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        let updates = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in self?.refresh() }
        updates.tolerance = 0.06
        RunLoop.main.add(updates, forMode: .common)
        clock = updates
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                              name: NSApplication.didChangeScreenParametersNotification, object: nil)
        refresh()
        if !trusted && !UserDefaults.standard.bool(forKey: "offeredAccessibility") {
            UserDefaults.standard.set(true, forKey: "offeredAccessibility")
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
    }

    private func add(_ item: NSMenuItem, title: String, action: Selector) {
        item.title = title
        item.action = action
        item.target = self
        menu.addItem(item)
    }

    func menuWillOpen(_ menu: NSMenu) { nextTrust = 0; refresh() }

    private func updateMenu() {
        let message: String
        if paused { message = "苍蝇已暂停" }
        else if !trusted { message = "需要辅助功能权限来定位废纸篓" }
        else {
            switch reading {
            case .items(0): message = "废纸篓是空的"
            case .items(let n): message = "废纸篓有 \(n) 件 · \(population(for: n)) 只苍蝇"
            case .needsPermission: message = "需要 Finder 自动化权限来计数"
            case .unavailable: message = "Finder 暂无响应，稍后自动重试"
            case nil: message = "正在查询废纸篓…"
            }
        }
        summary.title = message
        status.button?.toolTip = "trashfly · " + message
        access.isHidden = trusted
        automation.isHidden = reading != .needsPermission
        pause.title = paused ? "继续飞行" : "暂停苍蝇"
    }

    @objc private func openAccessibility() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        settings("Privacy_Accessibility")
    }

    @objc private func openAutomation() {
        settings("Privacy_Automation")
        askFinder = true
        nextCount = 0
        refresh()
    }

    private func settings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func togglePause() {
        paused.toggle()
        epoch += 1
        swarm.hide()
        if !paused { nextCount = 0; reading = nil }
        refresh()
        updateMenu()
    }

    @objc private func screensChanged() {
        epoch += 1
        swarm.hide()
        refresh()
    }

    private func refresh() {
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextTrust {
            let current = AXIsProcessTrusted()
            if current != trusted {
                trusted = current
                epoch += 1
                swarm.hide()
                reading = nil
                nextCount = 0
            }
            nextTrust = now + 1.5
            updateMenu()
        }
        guard trusted, !paused else { return }
        if !finderBusy && now >= nextCount { readCount() }
        guard swarm.isFlying, case .items = reading, !dockBusy,
              let primary = NSScreen.screens.first else { return }
        let primaryHeight = primary.frame.maxY
        let screens = NSScreen.screens.map {
            CGRect(x: $0.frame.minX, y: primaryHeight - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height)
        }
        let revision = epoch
        dockBusy = true
        dockQueue.async { [locator] in
            let placement = locator.placement(screens: screens, primaryHeight: primaryHeight)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.dockBusy = false
                if revision == self.epoch && !self.paused, case .items = self.reading { self.swarm.place(placement) }
            }
        }
    }

    private func readCount() {
        finderBusy = true
        let revision = epoch
        let request = askFinder
        askFinder = false
        finderQueue.async {
            let result = FinderTrash.count(requestPermission: request)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.finderBusy = false
                guard revision == self.epoch else { return }
                let interval: TimeInterval
                switch result {
                case .items(let n):
                    let previousCountKnown: Bool
                    if case .items = self.reading { previousCountKnown = true } else { previousCountKnown = false }
                    self.swarm.setPopulation(population(for: n), arriving: previousCountKnown)
                    interval = n == 0 ? 0.7 : 2.5
                case .needsPermission, .unavailable:
                    self.swarm.hide()
                    interval = result == .needsPermission ? 5 : 2.5
                }
                self.reading = result
                self.nextCount = ProcessInfo.processInfo.systemUptime + interval
                self.updateMenu()
                self.refresh()
            }
        }
    }
}

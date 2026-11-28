import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var removalMonitor: AppRemovalMonitor?
    private var finishingRemoval = false
    private let locator = DockLocator()
    private let dockQueue = DispatchQueue(label: "trashfly.dock", qos: .userInitiated)
    private let finderQueue = DispatchQueue(label: "trashfly.finder", qos: .utility)
    private let swarm = Swarm()
    private let menu = NSMenu()
    private let summary = NSMenuItem()
    private let access = NSMenuItem()
    private let automation = NSMenuItem()
    private let pause = NSMenuItem()
    private var accessibilityGuide: NSAlert?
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
        removalMonitor = AppRemovalMonitor(bundleURL: installedAt) { [weak self] reason in
            self?.finishRemoval(reason)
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
        add(access, title: "允许定位废纸篓…", action: #selector(showAccessibilityGuide))
        add(automation, title: "允许查询 Finder…", action: #selector(openAutomation))
        menu.addItem(.separator())
        add(pause, title: "暂停苍蝇", action: #selector(togglePause))
        menu.addItem(.separator())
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
        if !trusted { showAccessibilityGuide() }
    }

    private func add(_ item: NSMenuItem, title: String, action: Selector) {
        item.title = title
        item.action = action
        item.target = self
        menu.addItem(item)
    }

    private func finishRemoval(_ reason: AppRemovalMonitor.Removal) {
        guard !finishingRemoval else { return }
        finishingRemoval = true
        epoch += 1
        swarm.hide()
        dismissAccessibilityGuide()
        if reason == .trashed {
            resetAccessibility { self.exitAfterRemoval(resetSucceeded: $0) }
        } else {
            exitAfterRemoval(resetSucceeded: true)
        }
    }

    private func resetAccessibility(completion: @escaping (Bool) -> Void) {
        guard let id = Bundle.main.bundleIdentifier, !id.isEmpty else { completion(false); return }
        // An upgrade or another installed copy can still need the shared grant.
        let candidates = [Bundle.main.bundleURL] + NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
        if candidates.contains(where: { url in
            guard let values = try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey, .isDirectoryKey]),
                  values.isDirectory == true, values.volumeIsReadOnly != true,
                  !AppRemovalMonitor.isInTrash(url, roots: AppRemovalMonitor.trashRoots(for: url)) else { return false }
            return Bundle(url: url)?.bundleIdentifier == id
        }) { completion(true); return }

        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "Accessibility", id]
        reset.terminationHandler = { process in
            DispatchQueue.main.async { completion(process.terminationStatus == 0) }
        }
        do { try reset.run() } catch { completion(false) }
    }

    private func exitAfterRemoval(resetSucceeded: Bool) {
        NSWorkspace.shared.noteFileSystemChanged(Bundle.main.bundleURL.deletingLastPathComponent().path)
        if !resetSucceeded {
            let alert = NSAlert()
            alert.messageText = "trashfly 已移到废纸篓"
            alert.informativeText = "系统未能自动清理辅助功能记录。如果列表中仍有 trashfly，请在「系统设置 → 隐私与安全性 → 辅助功能」中选中它，点减号移除。"
            alert.addButton(withTitle: "完成")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        NSApp.terminate(nil)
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

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showAccessibilityGuide()
        return false
    }

    @objc private func showAccessibilityGuide() {
        guard !finishingRemoval, !AXIsProcessTrusted() else { return }
        if accessibilityGuide == nil {
            let guide = NSAlert()
            guide.messageText = "允许 trashfly 定位废纸篓"
            let bundle = Bundle.main
            let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            guide.informativeText = """
            在「辅助功能」中打开 trashfly 的开关，用来定位 Dock 上的废纸篓。

            如果重装后开关已打开，这里仍提示需要授权，请选中旧的 trashfly，点「−」移除，再点「+」添加下面这份应用并打开开关。如果从安装盘启动，请先退出，从「应用程序」重新打开。

            当前运行的是 trashfly \(version)
            \(bundle.bundleURL.path)
            """
            let settingsButton = guide.addButton(withTitle: "打开辅助功能设置")
            settingsButton.target = self
            settingsButton.action = #selector(openAccessibility)
            let reveal = guide.addButton(withTitle: "在 Finder 中显示当前应用")
            reveal.target = self
            reveal.action = #selector(revealRunningApp)
            let later = guide.addButton(withTitle: "稍后")
            later.target = self
            later.action = #selector(dismissAccessibilityGuide)
            later.keyEquivalent = "\u{1b}"
            accessibilityGuide = guide
            guide.layout()
            guide.window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        accessibilityGuide?.window.makeKeyAndOrderFront(nil)
    }

    @objc private func dismissAccessibilityGuide() {
        accessibilityGuide?.window.orderOut(nil)
        accessibilityGuide = nil
    }

    @objc private func revealRunningApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    @objc private func openAccessibility() {
        guard !AXIsProcessTrusted() else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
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
        guard !finishingRemoval else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextTrust {
            let current = AXIsProcessTrusted()
            if current != trusted {
                trusted = current
                if current { dismissAccessibilityGuide() }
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

import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let defaults = UserDefaults.standard
    private let powerMonitor = PowerMonitor()

    private var statusItem: NSStatusItem!
    private var appearanceObservation: NSKeyValueObservation?
    private var latestDevices: [AccessoryBattery] = []
    private var lastUpdated: Date = Date()

    // MARK: - Persisted Preferences

    private enum PrefKey {
        static let style = "menuBarStyle"
        static let colorful = "colorfulIndicator"
        static let pinnedIds = "pinnedDeviceIds"
    }

    private var menuBarStyle: MenuBarStyle {
        get {
            guard let raw = defaults.string(forKey: PrefKey.style),
                  let style = MenuBarStyle(rawValue: raw) else {
                return .iconPercent
            }
            return style
        }
        set {
            defaults.set(newValue.rawValue, forKey: PrefKey.style)
            updateStatusItem()
        }
    }

    private var colorfulIndicator: Bool {
        get { defaults.bool(forKey: PrefKey.colorful) }
        set {
            defaults.set(newValue, forKey: PrefKey.colorful)
            updateStatusItem()
        }
    }

    private var pinnedDeviceIds: [String] {
        get { defaults.stringArray(forKey: PrefKey.pinnedIds) ?? [] }
        set {
            defaults.set(newValue, forKey: PrefKey.pinnedIds)
            updateStatusItem()
        }
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleId = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                self?.updateStatusItem()
            }
        }

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        powerMonitor.onUpdate = { [weak self] devices, timestamp in
            guard let self else { return }
            self.latestDevices = devices
            self.lastUpdated = timestamp
            self.updateStatusItem()
        }
        powerMonitor.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        powerMonitor.stop()
        appearanceObservation?.invalidate()
    }

    // MARK: - Status Item Rendering

    private func activeDisplayDevices() -> (devices: [AccessoryBattery], isAuto: Bool) {
        let pinned = pinnedDeviceIds
        if !pinned.isEmpty {
            let matched = pinned.compactMap { id in latestDevices.first(where: { $0.id == id }) }
            if !matched.isEmpty {
                return (matched, false)
            }
        }

        // Default auto mode: pick connected keyboards; if none, fall back to first non-case accessory.
        let keyboards = latestDevices.filter { $0.kind == .keyboard }
        if !keyboards.isEmpty {
            return (keyboards, true)
        }
        if let first = latestDevices.first(where: { $0.kind != .batteryCase }) ?? latestDevices.first {
            return ([first], true)
        }
        return ([], true)
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let selected = activeDisplayDevices().devices
        let image = MenuBarRenderer.render(
            devices: selected,
            style: menuBarStyle,
            colorful: colorfulIndicator,
            appearance: button.effectiveAppearance
        )
        button.image = image

        if selected.isEmpty {
            button.toolTip = "KeyBattery：未检测到已连接的蓝牙键盘"
        } else {
            button.toolTip = selected
                .map { "\($0.name)：\($0.percentage)%" + ($0.isCharging ? "（充电中）" : "") }
                .joined(separator: "\n")
        }
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Refresh synchronously right as the user opens the menu so numbers are always fresh.
        powerMonitor.refresh()
        rebuildMenu(menu)
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let header = NSMenuItem(title: "蓝牙设备电量", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if latestDevices.isEmpty {
            let empty = NSMenuItem(title: "未检测到蓝牙外设电量", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            let pinnedSet = Set(pinnedDeviceIds)
            let autoSelection = activeDisplayDevices()
            let autoIds = autoSelection.isAuto ? Set(autoSelection.devices.map(\.id)) : Set<String>()

            for device in latestDevices {
                let item = NSMenuItem()
                let rowView = DeviceMenuRowView(
                    device: device,
                    isPinnedInMenuBar: pinnedSet.contains(device.id),
                    isAutoSelected: autoIds.contains(device.id)
                ) { [weak self] in
                    self?.togglePin(deviceId: device.id)
                }
                item.view = rowView
                menu.addItem(item)
            }

            let hint = NSMenuItem(title: "点击设备可固定 / 取消菜单栏常驻显示", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            hint.attributedTitle = NSAttributedString(
                string: "点击设备可固定 / 取消菜单栏常驻显示",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11),
                    .foregroundColor: NSColor.tertiaryLabelColor
                ]
            )
            menu.addItem(hint)
        }

        menu.addItem(.separator())

        // Style submenu
        let styleMenuItem = NSMenuItem(title: "显示样式", action: nil, keyEquivalent: "")
        let styleSubmenu = NSMenu()
        for style in MenuBarStyle.allCases {
            let opt = NSMenuItem(title: style.title, action: #selector(selectStyle(_:)), keyEquivalent: "")
            opt.target = self
            opt.representedObject = style.rawValue
            opt.state = (menuBarStyle == style) ? .on : .off
            styleSubmenu.addItem(opt)
        }
        styleSubmenu.addItem(.separator())

        let colorOpt = NSMenuItem(title: "彩色电量指示", action: #selector(toggleColorful(_:)), keyEquivalent: "")
        colorOpt.target = self
        colorOpt.state = colorfulIndicator ? .on : .off
        styleSubmenu.addItem(colorOpt)

        let resetPins = NSMenuItem(title: "恢复自动仅显示键盘", action: #selector(resetPinnedDevices(_:)), keyEquivalent: "")
        resetPins.target = self
        resetPins.isEnabled = !pinnedDeviceIds.isEmpty
        styleSubmenu.addItem(resetPins)

        styleMenuItem.submenu = styleSubmenu
        menu.addItem(styleMenuItem)

        // Launch at Login
        let launchItem = NSMenuItem(title: "开机自启动", action: #selector(toggleLaunchAtLogin(_:)), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = isLaunchAtLoginEnabled() ? .on : .off
        menu.addItem(launchItem)

        // Refresh + timestamp
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let refreshItem = NSMenuItem(
            title: "立即刷新（\(formatter.string(from: lastUpdated))）",
            action: #selector(manualRefresh(_:)),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 KeyBattery", action: #selector(quitApp(_:)), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Actions

    private func togglePin(deviceId: String) {
        var current = pinnedDeviceIds
        if let idx = current.firstIndex(of: deviceId) {
            current.remove(at: idx)
        } else {
            current.append(deviceId)
        }
        pinnedDeviceIds = current
    }

    @objc private func selectStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let style = MenuBarStyle(rawValue: raw) else { return }
        menuBarStyle = style
    }

    @objc private func toggleColorful(_ sender: NSMenuItem) {
        colorfulIndicator.toggle()
    }

    @objc private func resetPinnedDevices(_ sender: NSMenuItem) {
        pinnedDeviceIds = []
    }

    @objc private func manualRefresh(_ sender: NSMenuItem) {
        powerMonitor.refresh()
    }

    @objc private func quitApp(_ sender: NSMenuItem) {
        NSApp.terminate(nil)
    }

    // MARK: - Launch at Login (SMAppService with LaunchAgent fallback)

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.local.KeyBattery.plist")
    }

    private func isLaunchAtLoginEnabled() -> Bool {
        if #available(macOS 13.0, *) {
            if SMAppService.mainApp.status == .enabled {
                return true
            }
        }
        return FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        let currentlyEnabled = isLaunchAtLoginEnabled()
        if currentlyEnabled {
            if #available(macOS 13.0, *) {
                try? SMAppService.mainApp.unregister()
            }
            try? FileManager.default.removeItem(at: launchAgentURL)
        } else {
            var registeredViaSM = false
            if #available(macOS 13.0, *) {
                do {
                    try SMAppService.mainApp.register()
                    registeredViaSM = (SMAppService.mainApp.status == .enabled)
                } catch {
                    registeredViaSM = false
                }
            }
            if !registeredViaSM {
                writeLaunchAgentFallback()
            }
        }
    }

    private func writeLaunchAgentFallback() {
        let appExec = Bundle.main.executablePath ?? "/Applications/KeyBattery.app/Contents/MacOS/KeyBattery"
        let plist: [String: Any] = [
            "Label": "com.local.KeyBattery",
            "ProgramArguments": [appExec],
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        do {
            let dir = launchAgentURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: launchAgentURL, options: .atomic)
        } catch {
            NSSound.beep()
        }
    }
}

import Foundation
import IOKit
import IOKit.ps
import AppKit

// Private/SPI IOKit symbol present in IOKit.framework for querying accessory power sources
// (same backing API used by `pmset -g accps`).
@_silgen_name("IOPSCopyPowerSourcesByType")
private func IOPSCopyPowerSourcesByType(_ type: Int32) -> Unmanaged<CFTypeRef>?

// Darwin notify C API for event-driven accessory power source notifications.
@_silgen_name("notify_register_dispatch")
private func notify_register_dispatch(
    _ name: UnsafePointer<CChar>,
    _ outToken: UnsafeMutablePointer<Int32>,
    _ queue: DispatchQueue,
    _ handler: @escaping @convention(block) (Int32) -> Void
) -> UInt32

@_silgen_name("notify_cancel")
private func notify_cancel(_ token: Int32) -> UInt32

enum DeviceKind: Int, Comparable {
    case keyboard = 0
    case mouse = 1
    case trackpad = 2
    case headset = 3
    case batteryCase = 4
    case other = 5

    static func < (lhs: DeviceKind, rhs: DeviceKind) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var symbolName: String {
        switch self {
        case .keyboard: return "keyboard"
        case .mouse: return "computermouse"
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .headset: return "headphones"
        case .batteryCase: return "battery.100"
        case .other: return "dot.radiowaves.left.and.right"
        }
    }

    var chineseLabel: String {
        switch self {
        case .keyboard: return "键盘"
        case .mouse: return "鼠标"
        case .trackpad: return "触控板"
        case .headset: return "耳机"
        case .batteryCase: return "充电盒"
        case .other: return "外设"
        }
    }
}

struct AccessoryBattery: Equatable {
    let id: String
    let name: String
    let capacity: Int
    let maxCapacity: Int
    let lowWarnLevel: Int
    let isCharging: Bool
    let isCharged: Bool
    let transport: String
    let kind: DeviceKind
    let detailText: String?

    var percentage: Int {
        guard maxCapacity > 0 else { return max(0, min(100, capacity)) }
        return max(0, min(100, Int(round(Double(capacity) * 100.0 / Double(maxCapacity)))))
    }

    var isLow: Bool {
        !isCharging && percentage <= max(1, min(lowWarnLevel, 20))
    }
}

final class PowerMonitor {
    static let accessorySourceType: Int32 = 4

    var onUpdate: (([AccessoryBattery], Date) -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var darwinTokens: [Int32] = []
    private var fallbackTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var debounceWorkItem: DispatchWorkItem?
    private(set) var devices: [AccessoryBattery] = []
    private(set) var lastUpdated: Date = Date()

    func start() {
        registerIOKitNotification()
        registerDarwinNotifications()
        registerWakeNotification()
        startFallbackTimer()
        refresh()
    }

    func stop() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil

        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = nil
        }

        for token in darwinTokens where token != 0 {
            _ = notify_cancel(token)
        }
        darwinTokens.removeAll()

        fallbackTimer?.invalidate()
        fallbackTimer = nil

        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            wakeObserver = nil
        }
    }

    deinit {
        stop()
    }

    func refresh() {
        let fetched = Self.fetchAccessoryBatteries()
        devices = fetched
        lastUpdated = Date()
        onUpdate?(fetched, lastUpdated)
    }

    private func scheduleDebouncedRefresh() {
        debounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.refresh()
        }
        debounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
    }

    private func registerIOKitNotification() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { rawContext in
            guard let rawContext else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(rawContext).takeUnretainedValue()
            monitor.scheduleDebouncedRefresh()
        }
        if let unmanaged = IOPSNotificationCreateRunLoopSource(callback, context) {
            let source = unmanaged.takeRetainedValue()
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    private func registerDarwinNotifications() {
        let names = [
            "com.apple.system.accpowersources.source",
            "com.apple.system.accpowersources.timeremaining",
            "com.apple.system.powersources.source"
        ]
        for name in names {
            var token: Int32 = 0
            let status = name.withCString { cstr in
                notify_register_dispatch(cstr, &token, .main) { [weak self] _ in
                    self?.scheduleDebouncedRefresh()
                }
            }
            if status == 0 && token != 0 {
                darwinTokens.append(token)
            }
        }
    }

    private func registerWakeNotification() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Wait briefly for BLE peripherals to reconnect after wake.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                self?.refresh()
            }
        }
    }

    private func startFallbackTimer() {
        // Event-driven updates handle real-time changes; a gentle 60s timer with generous
        // tolerance guarantees eventual consistency while staying App-Nap friendly.
        let timer = Timer(timeInterval: 60.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 15.0
        RunLoop.main.add(timer, forMode: .common)
        fallbackTimer = timer
    }

    // MARK: - IOKit Fetching

    private static func fetchHIDUsageMap() -> [String: (page: Int, usage: Int)] {
        var map: [String: (page: Int, usage: Int)] = [:]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &iterator) == KERN_SUCCESS else {
            return map
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let uid = IORegistryEntryCreateCFProperty(
                service,
                "PhysicalDeviceUniqueID" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? String, !uid.isEmpty else {
                continue
            }
            let page = IORegistryEntryCreateCFProperty(
                service,
                "PrimaryUsagePage" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? Int ?? -1
            let usage = IORegistryEntryCreateCFProperty(
                service,
                "PrimaryUsage" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? Int ?? -1

            // Prefer explicit Keyboard (1, 6) or Mouse (1, 2) if multiple interfaces share a UID.
            if let existing = map[uid] {
                if existing.page == 1 && (existing.usage == 6 || existing.usage == 2) {
                    continue
                }
            }
            map[uid] = (page, usage)
        }
        return map
    }

    static func fetchAccessoryBatteries() -> [AccessoryBattery] {
        guard let blob = IOPSCopyPowerSourcesByType(accessorySourceType)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return []
        }

        let hidMap = fetchHIDUsageMap()
        var results: [AccessoryBattery] = []
        var seenIds = Set<String>()

        for item in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let type = desc["Type"] as? String, type == "InternalBattery" {
                continue
            }
            guard let name = desc["Name"] as? String, !name.isEmpty,
                  let capacity = desc["Current Capacity"] as? Int else {
                continue
            }

            let rawAccessoryId = (desc["Accessory Identifier"] as? String) ?? ""
            let partId = (desc["Part Identifier"] as? String) ?? ""
            let powerSourceId = (desc["Power Source ID"] as? Int).map(String.init) ?? name
            let stableId: String
            if !rawAccessoryId.isEmpty {
                stableId = partId.isEmpty ? rawAccessoryId : "\(rawAccessoryId)::\(partId)"
            } else {
                stableId = powerSourceId
            }

            guard seenIds.insert(stableId).inserted else { continue }

            let maxCap = (desc["Max Capacity"] as? Int) ?? 100
            let lowWarn = (desc["Low Warn Level"] as? Int) ?? 20
            let transport = (desc["Transport Type"] as? String) ?? "Bluetooth"

            let isCharging: Bool
            if let charging = desc["Is Charging"] as? Bool {
                isCharging = charging
            } else if let chargingInt = desc["Is Charging"] as? Int {
                isCharging = chargingInt != 0
            } else if let state = desc["Power Source State"] as? String {
                isCharging = (state == "AC Power")
            } else {
                isCharging = false
            }

            let isCharged: Bool
            if let charged = desc["Is Charged"] as? Bool {
                isCharged = charged
            } else if let chargedInt = desc["Is Charged"] as? Int {
                isCharged = chargedInt != 0
            } else {
                isCharged = false
            }

            let category = desc["Accessory Category"] as? String
            let hidUsage = hidMap[rawAccessoryId]
            let kind = inferKind(category: category, hidUsage: hidUsage, name: name)
            let detailText = buildDetailText(desc: desc, isCharging: isCharging)

            results.append(AccessoryBattery(
                id: stableId,
                name: name,
                capacity: capacity,
                maxCapacity: maxCap,
                lowWarnLevel: lowWarn,
                isCharging: isCharging,
                isCharged: isCharged,
                transport: transport,
                kind: kind,
                detailText: detailText
            ))
        }

        return results.sorted { lhs, rhs in
            if lhs.kind != rhs.kind { return lhs.kind < rhs.kind }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private static func inferKind(
        category: String?,
        hidUsage: (page: Int, usage: Int)?,
        name: String
    ) -> DeviceKind {
        if let cat = category?.lowercased() {
            if cat.contains("keyboard") { return .keyboard }
            if cat.contains("mouse") { return .mouse }
            if cat.contains("trackpad") { return .trackpad }
            if cat.contains("case") { return .batteryCase }
            if cat.contains("headset") || cat.contains("headphone") || cat.contains("audio") { return .headset }
        }

        if let usage = hidUsage, usage.page == 1 {
            if usage.usage == 6 { return .keyboard }
            if usage.usage == 2 { return .mouse }
        }

        let lower = name.lowercased()
        let keyboardHints = ["keyboard", "keychron", "hhkb", "nuphy", "lofree", "filco", "leopold", "realforce", "niz", "anne", "zmk", "qmk", "键盘"]
        if keyboardHints.contains(where: { lower.contains($0) }) { return .keyboard }
        if lower.contains("mouse") || lower.contains("lift") || lower.contains("mx master") || lower.contains("mx anywhere") || lower.contains("鼠标") {
            return .mouse
        }
        if lower.contains("trackpad") || lower.contains("触控板") { return .trackpad }
        if lower.contains("充电盒") || lower.contains("case") { return .batteryCase }
        if lower.contains("airpods") || lower.contains("headphone") || lower.contains("耳机") || lower.contains("助听器") {
            return .headset
        }
        return .other
    }

    private static func buildDetailText(desc: [String: Any], isCharging: Bool) -> String? {
        var parts: [String] = []
        if let combined = desc["Combined Parts"] as? [[String: Any]], !combined.isEmpty {
            var leftCap: Int?
            var rightCap: Int?
            for part in combined {
                guard let partId = part["Part Identifier"] as? String,
                      let cap = part["Current Capacity"] as? Int else { continue }
                if partId.lowercased() == "left" { leftCap = cap }
                if partId.lowercased() == "right" { rightCap = cap }
            }
            if let l = leftCap, let r = rightCap {
                parts.append("左 \(l)% · 右 \(r)%")
            }
        }
        if isCharging {
            parts.append("充电中")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

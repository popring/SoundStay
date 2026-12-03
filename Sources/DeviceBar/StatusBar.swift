import AppKit
import UserNotifications

/// Menu bar icon (lowest battery among connected devices) and its menu.
final class StatusBar: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let ble = BLEBattery()
    private let audio = AudioGuard()
    private var devices: [DeviceBattery] = []
    private var alerted: [String: Int] = [:]
    private var timer: Timer?

    override init() {
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false   // info rows have no action; keep them from rendering gray
        item.menu = menu
        ble.onUpdate = { [weak self] in self?.refresh() }
        audio.onSuggest = { [weak self] name in self?.askMicOnly(name) }
        audio.onRestore = { blocked, target in NSLog("output: \(blocked) → \(target)") }
        audio.start()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.ble.refresh()
            self?.refresh()
        }
    }

    private func refresh() {
        devices = Battery.merge(classic: Battery.classic(), ble: ble.readings)
        for d in devices {
            for l in d.levels where l.alerts {
                let key = d.name + "/" + l.label
                let (threshold, state) = Battery.crossed(percent: l.percent, alreadyAt: alerted[key])
                alerted[key] = state
                if let threshold { notifyLow(device: d.name, level: l, threshold: threshold) }
            }
        }
        render()
    }

    private func render() {
        guard let button = item.button else { return }
        let low = devices.compactMap(\.lowest).min()
        let symbol: String
        switch low ?? 100 {
        case ...10: symbol = "battery.0percent"
        case ...25: symbol = "battery.25percent"
        case ...50: symbol = "battery.50percent"
        case ...75: symbol = "battery.75percent"
        default:    symbol = "battery.100percent"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "设备电量")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.title = low.map { " \($0)%" } ?? ""
    }

    private func notifyLow(device: String, level: BatteryLevel, threshold: Int) {
        guard Bundle.main.bundleIdentifier != nil else { return }   // bare `swift run`: no bundle, no notifications
        let content = UNMutableNotificationContent()
        content.title = "\(device)\(level.label.isEmpty ? "" : " " + level.label) 电量 \(level.percent)%"
        content.body = "低于 \(threshold)%，记得充电"
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "\(device)/\(level.label)/\(threshold)", content: content, trigger: nil))
    }

    private func askMicOnly(_ name: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "把「\(name)」设为只当麦克风？"
        alert.informativeText = "它一连上就抢走了声音输出，你又手动切了回去。设好以后，它再连上时输出会自动切回原来的设备，它的麦克风照常能用。之后可以在菜单里改。"
        alert.addButton(withTitle: "设为只当麦克风")
        alert.addButton(withTitle: "不用")
        if alert.runModal() == .alertFirstButtonReturn {
            audio.setMicOnly(name, true)
        } else {
            audio.decline(name)
        }
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        ble.refresh()
        refresh()
        menu.removeAllItems()

        menu.addItem(header("设备电量"))
        if devices.isEmpty { menu.addItem(info("没有连接的蓝牙设备")) }
        for d in devices { menu.addItem(info("\(d.name)    \(d.summary)")) }

        menu.addItem(.separator())
        menu.addItem(header("声音输出"))
        menu.addItem(info("当前：\(audio.currentOutput)"))
        let sub = NSMenu()
        let names = Set(CoreAudioHW.outputs().map(\.name)).union(audio.micOnly).sorted()
        for name in names {
            let mi = NSMenuItem(title: name, action: #selector(toggleMicOnly(_:)), keyEquivalent: "")
            mi.target = self
            mi.state = audio.micOnly.contains(name) ? .on : .off
            mi.representedObject = name
            sub.addItem(mi)
        }
        let parent = NSMenuItem(title: "只当麦克风（不让它抢输出）", action: nil, keyEquivalent: "")
        parent.submenu = sub
        menu.addItem(parent)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func toggleMicOnly(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        audio.setMicOnly(name, sender.state != .on)
    }

    private func info(_ title: String) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        mi.isEnabled = true
        return mi
    }

    private func header(_ title: String) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        mi.isEnabled = false
        return mi
    }
}

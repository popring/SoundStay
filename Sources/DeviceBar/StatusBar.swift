import AppKit
import CoreAudio
import UserNotifications
import IOKit.ps

/// Menu bar icon (the Mac's battery by default, or any device picked in the menu) and its menu.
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
        // Instant update on plug / unplug, like the system battery icon this replaces.
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            Unmanaged<StatusBar>.fromOpaque(ctx!).takeUnretainedValue().refresh()
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.ble.refresh()
            self?.refresh()
        }
    }

    private func refresh() {
        devices = (Battery.mac().map { [$0] } ?? []) + Battery.merge(classic: Battery.classic(), ble: ble.readings)
        for d in devices where d.notify && !muted.contains(d.name) {
            for l in d.levels where l.alerts {
                let key = d.name + "/" + l.label
                let (threshold, state) = Battery.crossed(percent: l.percent, alreadyAt: alerted[key], line: alertLine)
                alerted[key] = state
                if let threshold { notifyLow(device: d.name, level: l, threshold: threshold) }
            }
        }
        render()
    }

    private func render() {
        guard let button = item.button else { return }
        // The picked device, or the Mac when it isn't connected right now.
        let shown = devices.first { $0.name == barDevice } ?? devices.first { $0.name == Battery.macName }
        let low = shown?.lowest
        let symbol: String
        switch low ?? 100 {
        case _ where shown?.charging == true: symbol = "battery.100percent.bolt"
        case ...10: symbol = "battery.0percent"
        case ...25: symbol = "battery.25percent"
        case ...50: symbol = "battery.50percent"
        case ...75: symbol = "battery.75percent"
        default:    symbol = "battery.100percent"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: L("设备电量", "Device battery"))
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.title = low.map { " \($0)%" } ?? ""
        button.toolTip = shown?.name
    }

    /// First alert line (second fires at half of it).
    private var alertLine: Int {
        get { UserDefaults.standard.object(forKey: "alertLine") as? Int ?? 20 }
        set { UserDefaults.standard.set(newValue, forKey: "alertLine") }
    }
    /// Devices whose low-battery alerts are off.
    private var muted: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "mutedDevices") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: "mutedDevices") }
    }

    @objc private func pickAlertLine(_ sender: NSMenuItem) {
        alertLine = sender.tag
        alerted = [:]   // re-evaluate against the new line
        refresh()
    }

    @objc private func toggleMuted(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        if muted.contains(name) { muted.remove(name) } else { muted.insert(name) }
    }

    @objc private func togglePreferBuiltIn(_ sender: NSMenuItem) {
        audio.preferBuiltInMic.toggle()
    }

    /// Device name shown in the menu bar; nil = this Mac.
    private var barDevice: String? {
        get { UserDefaults.standard.string(forKey: "barDevice") }
        set { UserDefaults.standard.set(newValue, forKey: "barDevice") }
    }

    @objc private func pickBarDevice(_ sender: NSMenuItem) {
        barDevice = sender.representedObject as? String
        render()
    }

    private func notifyLow(device: String, level: BatteryLevel, threshold: Int) {
        guard Bundle.main.bundleIdentifier != nil else { return }   // bare `swift run`: no bundle, no notifications
        let content = UNMutableNotificationContent()
        content.title = "\(device)\(level.label.isEmpty ? "" : " " + level.label) " + L("电量", "battery") + " \(level.percent)%"
        content.body = L("低于 \(threshold)%，记得充电", "Below \(threshold)% — time to charge")
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "\(device)/\(level.label)/\(threshold)", content: content, trigger: nil))
    }

    private func askMicOnly(_ name: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("把「\(name)」设为只当麦克风？", "Use \(name) as a microphone only?")
        alert.informativeText = L("它一连上就抢走了声音输出，你又手动切了回去。设好以后，它再连上时输出会自动切回原来的设备，它的麦克风照常能用。之后可以在菜单里改。",
                                  "It took over the sound output when it connected, and you switched back by hand. Once set, the output goes straight back to your previous device whenever it connects; its microphone keeps working. You can change this in the menu.")
        alert.addButton(withTitle: L("设为只当麦克风", "Mic Only"))
        alert.addButton(withTitle: L("不用", "No Thanks"))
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

        menu.addItem(header(L("设备电量（勾选的显示在菜单栏）", "Battery (checked one shows in the menu bar)")))
        if devices.isEmpty { menu.addItem(info(L("没有读到任何设备", "No devices found"))) }
        let shownName = devices.contains { $0.name == barDevice } ? barDevice! : Battery.macName
        for d in devices {
            let mi = NSMenuItem(title: "\(d.name)    \(d.summary)\(d.charging ? " ⚡︎" : "")",
                                action: #selector(pickBarDevice(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = d.name
            mi.state = d.name == shownName ? .on : .off
            menu.addItem(mi)
        }
        let alerts = NSMenu()
        for line in [10, 20, 30] {
            let mi = NSMenuItem(title: L("低于 \(line)% 和 \(line / 2)% 时提醒", "Alert below \(line)% and \(line / 2)%"), action: #selector(pickAlertLine(_:)), keyEquivalent: "")
            mi.target = self
            mi.tag = line
            mi.state = line == alertLine ? .on : .off
            alerts.addItem(mi)
        }
        alerts.addItem(.separator())
        alerts.addItem(header(L("提醒这些设备", "Alert for these devices")))
        for d in devices where d.notify {
            let mi = NSMenuItem(title: d.name, action: #selector(toggleMuted(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = d.name
            mi.state = muted.contains(d.name) ? .off : .on
            alerts.addItem(mi)
        }
        let alertsItem = NSMenuItem(title: L("低电量提醒", "Low Battery Alerts"), action: nil, keyEquivalent: "")
        alertsItem.submenu = alerts
        menu.addItem(alertsItem)

        menu.addItem(.separator())
        // Mic-only devices aren't offered as outputs: the guard would switch straight back.
        menu.addItem(header(L("声音输出", "Sound Output")))
        let curOut = CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultOutputDevice)
        for d in CoreAudioHW.outputs() where !audio.micOnly.contains(d.name) {
            menu.addItem(deviceItem(d, current: curOut, action: #selector(pickOutput(_:))))
        }
        menu.addItem(header(L("声音输入", "Sound Input")))
        let curIn = CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultInputDevice)
        for d in CoreAudioHW.inputs() {
            menu.addItem(deviceItem(d, current: curIn, action: #selector(pickInput(_:))))
        }
        let builtIn = NSMenuItem(title: L("耳机连上时用内建麦收音（保住耳机音质）", "Record with Built-in Mic When Headphones Connect (keeps their sound quality)"), action: #selector(togglePreferBuiltIn(_:)), keyEquivalent: "")
        builtIn.target = self
        builtIn.state = audio.preferBuiltInMic ? .on : .off
        menu.addItem(builtIn)
        let sub = NSMenu()
        let names = Set(CoreAudioHW.outputs().map(\.name)).union(audio.micOnly).sorted()
        for name in names {
            let mi = NSMenuItem(title: name, action: #selector(toggleMicOnly(_:)), keyEquivalent: "")
            mi.target = self
            mi.state = audio.micOnly.contains(name) ? .on : .off
            mi.representedObject = name
            sub.addItem(mi)
        }
        let parent = NSMenuItem(title: L("只当麦克风（不抢输出，耳机连上也保持用它收音）", "Mic Only (never the output; stays the input when headphones connect)"), action: nil, keyEquivalent: "")
        parent.submenu = sub
        menu.addItem(parent)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: L("退出", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    private func deviceItem(_ d: (id: AudioDeviceID, name: String), current: AudioDeviceID, action: Selector) -> NSMenuItem {
        let mi = NSMenuItem(title: d.name, action: action, keyEquivalent: "")
        mi.target = self
        mi.representedObject = d.id
        mi.state = d.id == current ? .on : .off
        return mi
    }

    @objc private func pickOutput(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? AudioDeviceID else { return }
        audio.pick(kAudioHardwarePropertyDefaultOutputDevice, id)
    }

    @objc private func pickInput(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? AudioDeviceID else { return }
        audio.pick(kAudioHardwarePropertyDefaultInputDevice, id)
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

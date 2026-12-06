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
    private var shownLine = 0
    private let settings = SettingsWindow()

    override init() {
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false   // info rows have no action; keep them from rendering gray
        item.menu = menu
        ble.onUpdate = { [weak self] in self?.refresh() }
        audio.start()
        // Settings window writes UserDefaults (theme, language, alert line): redraw from there.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.settings.retitle()
            self?.refresh()
        }
        refresh()
        // Instant update on plug / unplug and on every percent, like the system battery icon this replaces.
        // Common modes: the default mode is paused while a menu is open, which froze the number.
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            Unmanaged<StatusBar>.fromOpaque(ctx!).takeUnretainedValue().refresh()
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.ble.refresh()
            self?.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refresh() {
        if shownLine != alertLine { shownLine = alertLine; alerted = [:] }   // re-evaluate against a new line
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
        for mi in menu.items {   // the menu may be open: keep its rows on the same numbers as the bar
            if let d = devices.first(where: { $0.name == mi.representedObject as? String }) { mi.title = rowTitle(d) }
        }
    }

    private func rowTitle(_ d: DeviceBattery) -> String { "\(d.name)    \(d.summary)\(d.charging ? " ⚡︎" : "")" }

    private func render() {
        guard let button = item.button else { return }
        // The picked device, or the Mac when it isn't connected right now.
        let shown = devices.first { $0.name == barDevice } ?? devices.first { $0.name == Battery.macName }
        let theme = BatteryTheme.current
        let r = theme.render(percent: shown?.lowest, charging: shown?.charging == true, lowLine: alertLine)
        button.image = r.image
        button.imagePosition = theme.titleFirst ? .imageTrailing : .imageLeading
        button.title = r.title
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

    /// Device name shown in the menu bar; nil = this Mac (its name follows the language).
    private var barDevice: String? {
        get { UserDefaults.standard.string(forKey: "barDevice") }
        set { UserDefaults.standard.set(newValue, forKey: "barDevice") }
    }

    @objc private func pickBarDevice(_ sender: NSMenuItem) {
        let name = sender.representedObject as? String
        barDevice = name == Battery.macName ? nil : name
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

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        ble.refresh()
        refresh()
        menu.removeAllItems()

        menu.addItem(header(L("设备电量（勾选的显示在菜单栏）", "Battery (checked one shows in the menu bar)")))
        if devices.isEmpty { menu.addItem(info(L("没有读到任何设备", "No devices found"))) }
        let shownName = devices.contains { $0.name == barDevice } ? barDevice! : Battery.macName
        for d in devices {
            let mi = NSMenuItem(title: rowTitle(d), action: #selector(pickBarDevice(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = d.name
            mi.state = d.name == shownName ? .on : .off
            menu.addItem(mi)
        }
        menu.addItem(.separator())
        audioSection(AudioGuard.output, L("声音输出", "Sound Output"))
        audioSection(AudioGuard.input, L("声音输入", "Sound Input"))

        menu.addItem(.separator())
        let prefs = NSMenuItem(title: L("设置…", "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        menu.addItem(NSMenuItem(title: L("退出", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func audioSection(_ side: AudioGuard.Side, _ title: String) {
        menu.addItem(lockHeader(title, side))
        let cur = CoreAudioHW.getDefault(side.sel)
        for d in side.list() {
            let mi = NSMenuItem(title: d.name, action: #selector(pickAudio(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = (side.sel, d.id)
            mi.state = d.id == cur ? .on : .off
            menu.addItem(mi)
        }
    }

    /// Section header with the section's lock switch on its trailing side, the way the system's
    /// Wi-Fi and Bluetooth menus carry theirs. A view-based item: flipping the switch keeps the menu open.
    private func lockHeader(_ title: String, _ side: AudioGuard.Side) -> NSMenuItem {
        let name = NSTextField(labelWithString: title)
        name.font = .menuFont(ofSize: 0)
        name.textColor = .tertiaryLabelColor
        let lock = NSTextField(labelWithString: L("锁定", "Lock"))
        lock.font = .menuFont(ofSize: 0)
        lock.textColor = .secondaryLabelColor
        let toggle = MenuSwitch(isOn: audio.isLocked(side))
        toggle.target = self
        toggle.action = #selector(toggleLock(_:))
        toggle.tag = side.sel == AudioGuard.output.sel ? 0 : 1
        toggle.setAccessibilityLabel(toggle.tag == 0 ? L("锁定声音输出", "Lock sound output") : L("锁定声音输入", "Lock sound input"))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [name, spacer, lock, toggle])
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 0, left: 30, bottom: 0, right: 18)   // the menu's own title inset and shortcut margin
        row.translatesAutoresizingMaskIntoConstraints = false
        // Same height as a text row; the menu stretches the width.
        let view = NSView(frame: NSRect(x: 0, y: 0, width: row.fittingSize.width + 24, height: 24))
        view.autoresizingMask = .width
        view.addSubview(row)
        NSLayoutConstraint.activate([row.leadingAnchor.constraint(equalTo: view.leadingAnchor), row.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                                     row.topAnchor.constraint(equalTo: view.topAnchor), row.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        let mi = NSMenuItem()
        mi.view = view
        return mi
    }

    @objc private func pickAudio(_ sender: NSMenuItem) {
        guard let (sel, id) = sender.representedObject as? (AudioObjectPropertySelector, AudioDeviceID) else { return }
        audio.pick(sel == AudioGuard.output.sel ? AudioGuard.output : AudioGuard.input, id)
    }

    @objc private func toggleLock(_ sender: MenuSwitch) {
        audio.setLocked(sender.tag == 0 ? AudioGuard.output : AudioGuard.input, sender.isOn)
    }

    @objc private func openSettings() {
        settings.show(audio: audio) { [weak self] in self?.devices ?? [] }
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

/// A mini switch for menu rows. NSSwitch doesn't work there: a menu's window is never key,
/// so it draws itself in the inactive gray whether it's on or off.
final class MenuSwitch: NSControl {
    private(set) var isOn: Bool
    private let track = CALayer(), knob = CALayer()

    init(isOn: Bool) {
        self.isOn = isOn
        // macOS 26 widened the switch and stretched its knob into a capsule.
        var wide = false
        if #available(macOS 26, *) { wide = true }
        super.init(frame: NSRect(x: 0, y: 0, width: wide ? 34 : 26, height: 15))
        wantsLayer = true
        track.cornerRadius = 7.5
        knob.cornerRadius = 6.5
        knob.backgroundColor = .white
        knob.shadowOpacity = 0.25; knob.shadowRadius = 1; knob.shadowOffset = CGSize(width: 0, height: -0.5)
        knob.bounds.size = CGSize(width: wide ? 20 : 13, height: 13)
        layer?.addSublayer(track); layer?.addSublayer(knob)
        setAccessibilityRole(.checkBox); setAccessibilitySubrole(.switch)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { frame.size }
    override func viewDidChangeEffectiveAppearance() { needsLayout = true }

    /// Own sublayers, so the knob slides and the track changes color with the layers' implicit animation.
    override func layout() {
        super.layout()
        track.frame = bounds
        knob.position = CGPoint(x: isOn ? bounds.maxX - 1 - knob.bounds.width / 2 : 1 + knob.bounds.width / 2, y: bounds.midY)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.backgroundColor = (isOn ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(0.16)).cgColor
        }
        setAccessibilityValue(isOn)
    }

    override func mouseDown(with event: NSEvent) { _ = accessibilityPerformPress() }
    override func accessibilityPerformPress() -> Bool {
        isOn.toggle()
        needsLayout = true
        sendAction(action, to: target)
        return true
    }
}

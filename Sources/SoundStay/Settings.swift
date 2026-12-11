import AppKit
import ServiceManagement
import SwiftUI

/// The Settings window: a standard Mac preferences window, one toolbar tab per topic,
/// resizing to each tab's content.
final class SettingsWindow {
    private var window: NSWindow?
    private var tabs: SettingsTabs?

    func show(audio: AudioGuard, devices: @escaping () -> [DeviceBattery]) {
        if window == nil {
            let t = SettingsTabs(audio: audio, devices: devices)
            // Minimize / zoom stay dimmed: no .miniaturizable / .resizable (HIG: settings windows).
            let w = NSWindow(contentViewController: t)
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            window = w; tabs = t
            t.fit(animated: false)
            t.prefetchSizes()
            w.center()
        }
        retitle()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func retitle() { tabs?.retitle() }
}

/// Toolbar tabs, one per pane. The window title follows the visible pane, the last pane opened comes
/// back next time.
final class SettingsTabs: NSTabViewController {
    private static let paneKey = "settingsPane"

    private let audio: AudioGuard
    private let devices: () -> [DeviceBattery]

    init(audio: AudioGuard, devices: @escaping () -> [DeviceBattery]) {
        self.audio = audio
        self.devices = devices
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        // We do the transition ourselves (see fit): the built-in one shows the new pane clipped to the old
        // size, waits ~0.6 s for its size, then snaps the window — measured, and it looks broken.
        transitionOptions = []
        for page in SettingsPage.allCases {
            let host = NSHostingController(rootView: SettingsView(page: page, audio: audio, devices: devices))
            // No constraints from the pane: they would force the window to the new size instantly
            // (measured: a one-frame jump). fit() measures the pane and animates the window instead.
            host.sizingOptions = []
            host.view.wantsLayer = true   // so the fade-in actually animates
            let item = NSTabViewItem(viewController: host)
            item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)
            addTabViewItem(item)
        }
        retitle()
        selectedTabViewItemIndex = min(UserDefaults.standard.integer(forKey: Self.paneKey), tabViewItems.count - 1)
        // A setting can change the visible pane's height (the style preview, the language): follow it
        // once SwiftUI has redrawn.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.view.window?.isVisible == true else { return }
            let now = Self.contentSettings()
            guard now != self.lastSettings else { return }   // e.g. our own "last pane" write: nothing to re-measure
            self.lastSettings = now
            self.sizes.removeAll()
            DispatchQueue.main.async { self.fit(animated: true) }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Labels and the window title follow the language setting (the title comes from the pane's title).
    func retitle() {
        for (item, page) in zip(tabViewItems, SettingsPage.allCases) {
            item.label = page.title
            item.viewController?.title = page.title
        }
        if let item = tabView.selectedTabViewItem { view.window?.title = item.label }
    }

    override func tabView(_ tabView: NSTabView, willSelect item: NSTabViewItem?) {
        item?.viewController?.view.alphaValue = 0   // revealed by fit once the window has its size
        super.tabView(tabView, willSelect: item)
    }

    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        UserDefaults.standard.set(selectedTabViewItemIndex, forKey: Self.paneKey)
        fit(animated: view.window?.isVisible == true)
    }


    private var target: NSRect?
    private var animating = false

    private var sizes: [SettingsPage: CGSize] = [:]
    private var measurers: [SettingsPage: NSHostingController<SettingsView>] = [:]
    private lazy var lastSettings = Self.contentSettings()

    /// The settings that change what a pane shows (and so its height).
    private static func contentSettings() -> String {
        ["theme", "language", "alertLine", "mutedDevices", "lockOutput", "lockInput"]
            .map { String(describing: UserDefaults.standard.object(forKey: $0)) }.joined(separator: "|")
    }

    /// The pane's content height, from an unpinned copy (the live pane fills the window, so it can't tell).
    /// Cached per pane until a content setting changes.
    private func measure(_ page: SettingsPage) -> CGSize {
        if let size = sizes[page] { return size }
        let root = SettingsView(page: page, audio: audio, devices: devices, pinned: false)
        let m = measurers[page] ?? NSHostingController(rootView: root)
        m.rootView = root   // re-reads the current settings
        measurers[page] = m
        let size = m.sizeThatFits(in: CGSize(width: SettingsView.width, height: 0))   // height 0: the least it needs
        sizes[page] = size
        return size
    }

    /// Measure and lay out the other panes while idle, so the first switch to each doesn't wait for it.
    func prefetchSizes() {
        for (i, page) in SettingsPage.allCases.enumerated() {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                _ = self.measure(page)
                if let v = self.tabViewItems[i].viewController?.view, v.superview == nil {
                    v.frame = self.tabView.bounds
                    v.layoutSubtreeIfNeeded()
                }
            }
        }
    }

    /// Resize the window to the visible pane, top edge fixed, then fade the pane in —
    /// the way Apple's own settings windows switch panes.
    func fit(animated: Bool) {
        guard let window = view.window, let pane = tabView.selectedTabViewItem?.viewController,
              SettingsPage.allCases.indices.contains(selectedTabViewItemIndex) else { return }
        let size = measure(SettingsPage.allCases[selectedTabViewItemIndex])
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        if animating && frame == target { return }   // already on its way there
        target = frame
        let reveal = {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                pane.view.animator().alphaValue = 1
            }
        }
        guard animated else {
            window.setFrame(frame, display: true)
            pane.view.alphaValue = 1
            return
        }
        guard frame != window.frame else { if pane.view.alphaValue < 1 { reveal() }; return }
        animating = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = min(0.22, max(0.08, abs(frame.height - window.frame.height) / 600))   // small change, short move
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            ctx.allowsImplicitAnimation = true
            window.animator().setFrame(frame, display: true)
        }, completionHandler: { [weak self] in
            guard self?.target == frame else { return }   // superseded by a newer size
            self?.animating = false
            reveal()
        })
    }
}

enum SettingsPage: CaseIterable {
    case general, look, alerts, sound
    var title: String {
        switch self {
        case .general: return L("通用", "General")
        case .look:    return L("外观", "Appearance")
        case .alerts:  return L("提醒", "Alerts")
        case .sound:   return L("声音", "Sound")
        }
    }
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .look:    return "paintbrush"
        case .alerts:  return "bell.badge"
        case .sound:   return "speaker.wave.2"
        }
    }
}

final class Tick: ObservableObject { @Published var n = 0 }

struct SettingsView: View {
    static let width: CGFloat = 540
    let page: SettingsPage
    let audio: AudioGuard
    let devices: () -> [DeviceBattery]
    var pinned = true
    // Any change to these redraws the view, which re-reads L() — that's what makes the language switch live.
    @AppStorage("language") private var language = "system"
    @AppStorage("theme") private var theme = BatteryTheme.classic.rawValue
    @AppStorage("alertLine") private var alertLine = 20
    @AppStorage("lockOutput") private var lockOutput = false
    @AppStorage("lockInput") private var lockInput = false
    @ObservedObject var tick = Tick()   // for values @AppStorage can't hold (login item, muted list); @State is a macro CLT can't expand

    // Classic Mac preferences layout (as in Calendar's settings): right-aligned labels with colons,
    // controls in one column, checkboxes, pop-up menus, thin dividers between groups.
    var body: some View {
        Group {
            switch page {
            case .general: general
            case .look: look
            case .alerts: alerts
            case .sound: sound
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        // Fill the window and keep the top edge put while it animates; overflow is cut off at the bottom.
        .frame(minHeight: pinned ? 0 : nil, maxHeight: pinned ? .infinity : nil, alignment: .top)
        .id(language)
    }

    private var general: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 14) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                Toggle(L("登录时打开 SoundStay", "Open SoundStay at login"), isOn: Binding(
                    get: { _ = tick.n; return SMAppService.mainApp.status == .enabled },
                    set: { on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        tick.n += 1
                    }))
                .disabled(Bundle.main.bundleIdentifier == nil)
            }
            GridRow {
                label(L("语言：", "Language:"))
                Picker("", selection: $language) {
                    Text(L("跟随系统", "System")).tag("system")
                    Divider()
                    Text("中文").tag("zh")
                    Text("English").tag("en")
                }
                .labelsHidden().fixedSize()
            }
            rule
            GridRow {
                label(L("系统电池图标：", "System battery icon:"))
                VStack(alignment: .leading, spacing: 6) {
                    Button(L("打开控制中心设置…", "Open Control Center Settings…")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!)
                    }
                    Text(L("在「电池」里关掉「在菜单栏中显示」，让 SoundStay 替代它。",
                           "Under Battery, turn off Show in Menu Bar to let SoundStay take its place."))
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Right-aligned row label, the classic Mac preferences way.
    private func label(_ text: String) -> some View {
        Text(text).gridColumnAlignment(.trailing)
    }

    /// A full-width divider between groups.
    private var rule: some View {
        Divider().gridCellColumns(2).padding(.vertical, 4)
    }

    private var look: some View {
        VStack(alignment: .leading, spacing: 16) {
            themeTiles
            if (BatteryTheme(rawValue: theme) ?? .classic).isPicture {   // the others read plainly at a glance
                VStack(alignment: .leading, spacing: 16) {
                    Divider()
                    statesStrip
                }
                .transition(.opacity)   // fades while the window grows / shrinks around it
            }
        }
    }

    private var alerts: some View {
        let list = devices().filter(\.notify)
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 14) {
            GridRow {
                label(L("提醒时机：", "Alert when:"))
                Picker("", selection: $alertLine) {
                    ForEach([10, 20, 30], id: \.self) { Text(L("低于 \($0)%，降到 \($0 / 2)% 再提醒一次", "Below \($0)%, again at \($0 / 2)%")).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            rule
            GridRow {
                label(L("提醒这些设备：", "Alert for:"))
                VStack(alignment: .leading, spacing: 8) {
                    if list.isEmpty {
                        Text(L("连上蓝牙鼠标、耳机后会出现在这里。", "Bluetooth mice and headphones show up here once connected."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(list, id: \.name) { d in
                        Toggle(isOn: Binding(
                            get: { _ = tick.n; return !muted.contains(d.name) },
                            set: { on in
                                var m = muted
                                if on { m.remove(d.name) } else { m.insert(d.name) }
                                UserDefaults.standard.set(m.sorted(), forKey: "mutedDevices")
                                tick.n += 1
                            })) {
                            HStack(spacing: 8) {
                                Text(d.name)
                                Text(d.summary).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }

    private var sound: some View {
        VStack(alignment: .leading, spacing: 10) {
            lockRow(L("锁定声音输出", "Lock sound output"), AudioGuard.output, $lockOutput)
            lockRow(L("锁定声音输入", "Lock sound input"), AudioGuard.input, $lockInput)
            Text(L("锁定后，只有在这个菜单里选的设备才算数：新设备连上、戴上 AirPods、在控制中心或系统设置里切换，都会被切回来。锁定的设备断开时，回到你之前在菜单里选过、还连着的那个。",
                   "Once locked, only a pick from this menu counts: a device connecting, AirPods going into your ears, or a switch in Control Center or System Settings all get switched back. If the locked device disconnects, sound goes back to the one you picked in the menu before that's still connected."))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Four tiles, each a slice of menu bar showing that theme with this Mac's battery right now.
    private var themeTiles: some View {
        let mac = Battery.mac()
        let p = mac?.lowest ?? 76, charging = mac?.charging ?? false
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
            ForEach(BatteryTheme.allCases, id: \.rawValue) { t in
                let on = theme == t.rawValue
                Button { withAnimation(.easeInOut(duration: 0.2)) { theme = t.rawValue } } label: {
                    VStack(spacing: 6) {
                        preview(t, p, charging)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 2.5).opacity(on ? 1 : 0))
                        Text(t.title).font(.callout).foregroundStyle(on ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    /// A picture-only style at six levels, unplugged and charging: every color and shape it goes through.
    private var statesStrip: some View {
        let t = BatteryTheme(rawValue: theme) ?? .classic
        let levels = [100, 70, 50, 30, 15, 0]
        return Grid(alignment: .center, horizontalSpacing: 6, verticalSpacing: 10) {
            ForEach([false, true], id: \.self) { charging in
                GridRow {
                    Image(systemName: charging ? "bolt.fill" : "battery.50percent")
                        .foregroundStyle(.secondary)
                        .help(charging ? L("充电时", "Charging") : L("用电池时", "On battery"))
                    ForEach(levels, id: \.self) { p in
                        preview(t, p, charging).fixedSize().frame(maxWidth: .infinity, minHeight: 20)
                    }
                }
            }
            GridRow {
                Color.clear.frame(width: 1, height: 1)
                ForEach(levels, id: \.self) { p in
                    Text("\(p)%").font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func preview(_ t: BatteryTheme, _ p: Int, _ charging: Bool) -> some View {
        let r = t.render(percent: p, charging: charging, lowLine: alertLine)
        let title = Text(r.title).font(.system(size: 13).monospacedDigit())
        return HStack(spacing: t.titleFirst ? 4 : 0) {
            if t.titleFirst && !r.title.isEmpty { title }
            if let img = r.image { Image(nsImage: img) }
            if !t.titleFirst && !r.title.isEmpty { title }
        }
    }

    private var muted: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "mutedDevices") ?? []) }

    private func lockRow(_ title: String, _ side: AudioGuard.Side, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: Binding(get: { on.wrappedValue }, set: { audio.setLocked(side, $0) })) {
            HStack(spacing: 8) {
                Text(title)
                if on.wrappedValue { Text(audio.current(side)).foregroundStyle(.secondary) }
            }
        }
    }
}

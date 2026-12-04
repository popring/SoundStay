import AppKit
import ServiceManagement
import SwiftUI

/// The Settings window: general, menu bar look, alerts, sound locks.
final class SettingsWindow {
    private var window: NSWindow?

    func show(audio: AudioGuard, devices: @escaping () -> [DeviceBattery]) {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(audio: audio, devices: devices)))
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        retitle()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func retitle() { window?.title = L("DeviceBar 设置", "DeviceBar Settings") }
}

final class Tick: ObservableObject { @Published var n = 0 }

private struct SettingsView: View {
    let audio: AudioGuard
    let devices: () -> [DeviceBattery]
    // Any change to these redraws the view, which re-reads L() — that's what makes the language switch live.
    @AppStorage("language") private var language = "system"
    @AppStorage("theme") private var theme = BatteryTheme.classic.rawValue
    @AppStorage("alertLine") private var alertLine = 20
    @AppStorage("lockOutput") private var lockOutput = false
    @AppStorage("lockInput") private var lockInput = false
    @ObservedObject var tick = Tick()   // for values @AppStorage can't hold (login item, muted list); @State is a macro CLT can't expand

    var body: some View {
        Form {
            Section {
                Toggle(L("开机时启动", "Launch at login"), isOn: Binding(
                    get: { _ = tick.n; return SMAppService.mainApp.status == .enabled },
                    set: { on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        tick.n += 1
                    }))
                .disabled(Bundle.main.bundleIdentifier == nil)
                Picker(L("语言", "Language"), selection: $language) {
                    Text(L("跟随系统", "System")).tag("system")
                    Text("中文").tag("zh")
                    Text("English").tag("en")
                }
            }

            Section(L("菜单栏图标", "Menu bar icon")) {
                themeTiles
                statesStrip
                LabeledContent {
                    Button(L("打开…", "Open…")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!)
                    }
                } label: {
                    Text(L("隐藏系统电池图标", "Hide the system battery icon"))
                    Text(L("在「电池」里关掉「在菜单栏中显示」", "Turn off Show in Menu Bar under Battery"))
                }
            }

            Section(L("低电量提醒", "Low battery alerts")) {
                Picker(L("提醒线", "Alert at"), selection: $alertLine) {
                    ForEach([10, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
                }
                .pickerStyle(.segmented)
                let list = devices().filter(\.notify)
                if list.isEmpty {
                    Text(L("连上蓝牙鼠标、耳机后会出现在这里", "Bluetooth mice and headphones show up here once connected"))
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
                        Text(d.name)
                        Text(d.summary).monospacedDigit()
                    }
                }
            }

            Section {
                lockRow(L("锁定声音输出", "Lock sound output"), AudioGuard.output, $lockOutput)
                lockRow(L("锁定声音输入", "Lock sound input"), AudioGuard.input, $lockInput)
            } header: {
                Text(L("声音", "Sound"))
            } footer: {
                Text(L("新设备连上也不会被抢走。在菜单里点选的设备就是新的锁定。",
                       "New devices can't take over. Whatever you pick in the menu becomes the lock."))
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .id(language)
    }

    /// Four tiles, each a slice of menu bar showing that theme with this Mac's battery right now.
    private var themeTiles: some View {
        let mac = Battery.mac()
        let p = mac?.lowest ?? 76, charging = mac?.charging ?? false
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
            ForEach(BatteryTheme.allCases, id: \.rawValue) { t in
                let on = theme == t.rawValue
                Button { theme = t.rawValue } label: {
                    VStack(spacing: 6) {
                        preview(t, p, charging)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                            .overlay(RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: on ? 2 : 1))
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

    /// The picked style at six levels, unplugged and charging: every color and shape it goes through.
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
            if !t.showsNumber {   // picture-only styles: say which level each column is
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    ForEach(levels, id: \.self) { p in
                        Text("\(p)%").font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func preview(_ t: BatteryTheme, _ p: Int, _ charging: Bool) -> some View {
        let r = t.render(percent: p, charging: charging, lowLine: alertLine)
        return HStack(spacing: 0) {
            if let img = r.image { Image(nsImage: img) }
            if !r.title.isEmpty { Text(r.title).font(.system(size: 13).monospacedDigit()) }
        }
    }

    private var muted: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "mutedDevices") ?? []) }

    private func lockRow(_ title: String, _ side: AudioGuard.Side, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: Binding(get: { on.wrappedValue }, set: { audio.setLocked(side, $0) })) {
            Text(title)
            if on.wrappedValue { Text(audio.current(side)) }
        }
    }
}

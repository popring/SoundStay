import AppKit
import CoreAudio
import ServiceManagement
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBar?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        migrateSettingsFromDeviceBar()
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        statusBar = StatusBar()
        enableLaunchAtLoginOnFirstRun()
    }

    /// 0.3.0 renamed DeviceBar → SoundStay, which changed the bundle id: copy the old settings once.
    /// `launchAtLoginDefaulted` stays behind so the renamed app registers its own login item.
    private func migrateSettingsFromDeviceBar() {
        let defaults = UserDefaults.standard
        let doneKey = "migratedFromDeviceBar"
        guard !defaults.bool(forKey: doneKey) else { return }
        if let old = defaults.persistentDomain(forName: "dev.popring.devicebar") {
            // Check this app's own domain, not `object(forKey:)`: that also sees the global domain,
            // so a per-app AppleLanguages would look "already set" and get dropped.
            let mine = Bundle.main.bundleIdentifier.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
            for (key, value) in old where key != "launchAtLoginDefaulted" && mine[key] == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: doneKey)
    }

    /// On once, for an installed copy only; after that System Settings → Login Items owns it.
    private func enableLaunchAtLoginOnFirstRun() {
        let key = "launchAtLoginDefaulted"
        guard !UserDefaults.standard.bool(forKey: key),
              Bundle.main.bundlePath.contains("/Applications/") else { return }
        try? SMAppService.mainApp.register()
        UserDefaults.standard.set(true, forKey: key)
    }
}

/// `--check`: assertions on the pure decision logic. Non-zero exit on failure.
func runChecks() -> Never {
    func expect(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }

    var r = Battery.crossed(percent: 19, alreadyAt: nil)
    expect(r.alert == 20 && r.state == 20, "first drop below 20 alerts at 20")
    r = Battery.crossed(percent: 15, alreadyAt: 20)
    expect(r.alert == nil && r.state == 20, "no repeat at 20")
    r = Battery.crossed(percent: 9, alreadyAt: 20)
    expect(r.alert == 10 && r.state == 10, "second alert at 10")
    r = Battery.crossed(percent: 5, alreadyAt: 10)
    expect(r.alert == nil, "no repeat at 10")
    r = Battery.crossed(percent: 8, alreadyAt: nil)
    expect(r.alert == 10, "starting below 10 alerts at 10 only")
    r = Battery.crossed(percent: 23, alreadyAt: 20)
    expect(r.alert == nil && r.state == 20, "21–25 keeps state (no flapping)")
    r = Battery.crossed(percent: 30, alreadyAt: 10)
    expect(r.alert == nil && r.state == nil, "recharged re-arms")

    // Locks: the most recent pick that's connected wins; nothing connected → leave macOS alone.
    let spk = "MacBook Pro Speakers", mac = "MacBook Pro Microphone", dji = "DJI Mic", pods = "AirPods"
    expect(AudioGuard.lockTarget(current: dji, history: [pods, spk], present: [spk, dji]) == spk, "mic took output, AirPods gone → speakers")
    expect(AudioGuard.lockTarget(current: dji, history: [pods, spk], present: [spk, dji, pods]) == pods, "mic took output → back to AirPods")
    expect(AudioGuard.lockTarget(current: pods, history: [dji, mac], present: [mac, pods, dji]) == dji, "headphones took input → back to DJI")
    expect(AudioGuard.lockTarget(current: pods, history: [dji, mac], present: [mac, pods]) == mac, "no DJI → built-in mic, not the headphones'")
    expect(AudioGuard.lockTarget(current: dji, history: [dji, mac], present: [mac, dji]) == nil, "already on the lock")
    expect(AudioGuard.lockTarget(current: pods, history: [], present: [mac, pods]) == nil, "no picks yet → leave it")
    expect(AudioGuard.lockTarget(current: pods, history: ["Gone"], present: [mac, pods]) == nil, "no pick connected → leave it")
    expect(AudioGuard.remembering(mac, in: [dji, mac]) == [mac, dji], "pick moves to front, no duplicate")
    expect(AudioGuard.remembering("x", in: (1...8).map(String.init)).count == 8, "history capped at 8")

    expect(Battery.crossed(percent: 29, alreadyAt: nil, line: 30).alert == 30, "custom line 30")
    expect(Battery.crossed(percent: 14, alreadyAt: 30, line: 30).alert == 15, "second alert at half")
    expect(Battery.crossed(percent: 19, alreadyAt: nil, line: 10).alert == nil, "line 10 quiet at 19")

    let merged = Battery.merge(classic: [DeviceBattery(name: "Mouse", levels: []),
                                         DeviceBattery(name: "Mic", levels: [BatteryLevel(label: "", percent: 90)])],
                               ble: ["Mouse": 88, "Mic": 10])
    expect(merged[0].levels.first?.percent == 88, "BLE fills missing")
    expect(merged[1].levels.first?.percent == 90, "system reading wins")

    print("ok")
    exit(0)
}

/// `--dump`: print what the app sees, no UI.
func runDump() -> Never {
    let ble = BLEBattery()
    RunLoop.main.run(until: Date().addingTimeInterval(2))   // let CoreBluetooth power on and connect
    ble.refresh()
    RunLoop.main.run(until: Date().addingTimeInterval(3))
    print("Battery:")
    for d in (Battery.mac().map { [$0] } ?? []) + Battery.merge(classic: Battery.classic(), ble: ble.readings) { print("  \(d.name)  \(d.summary)\(d.charging ? " charging" : "")") }
    let guardian = AudioGuard()
    print("Output: \(guardian.current(AudioGuard.output))")
    print("Input: \(guardian.current(AudioGuard.input))")
    print("Output devices: \(CoreAudioHW.outputs().map(\.name).joined(separator: " / "))")
    for side in [AudioGuard.output, AudioGuard.input] {
        print("Lock \(side.key): \(guardian.isLocked(side) ? "on" : "off"), picks: \(guardian.history(side).joined(separator: " → "))")
    }
    print("Log: \(Log.url.path)")
    exit(0)
}

let args = CommandLine.arguments
if args.contains("--check") { runChecks() }
if args.contains("--dump") { runDump() }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()

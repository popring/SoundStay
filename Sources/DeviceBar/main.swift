import AppKit
import CoreAudio
import ServiceManagement
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBar?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        statusBar = StatusBar()
        enableLaunchAtLoginOnFirstRun()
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

    let outs = ["MacBook Pro Speakers", "DJI Mic", "AirPods"]
    expect(AudioGuard.restoreTarget(lastGood: "AirPods", outputs: outs, micOnly: ["DJI Mic"]) == "AirPods", "back to previous")
    expect(AudioGuard.restoreTarget(lastGood: "Gone", outputs: outs, micOnly: ["DJI Mic"]) == "MacBook Pro Speakers", "previous gone → first (built-in)")
    expect(AudioGuard.restoreTarget(lastGood: nil, outputs: ["DJI Mic"], micOnly: ["DJI Mic"]) == nil, "nothing else → leave it")

    let mac = "MacBook Pro Microphone", dji: Set<String> = ["DJI Mic"]
    let ins = [mac, "AirPods", "DJI Mic"]
    func target(_ cur: String, auto: Bool = true, inputs: [String] = ins, builtIn: Bool = false) -> String? {
        AudioGuard.inputTarget(current: cur, auto: auto, inputs: inputs, builtIn: mac, micOnly: dji, preferBuiltIn: builtIn)
    }
    expect(target("AirPods") == "DJI Mic", "headphones took input → back to DJI")
    expect(target("AirPods", builtIn: true) == "DJI Mic", "DJI beats built-in")
    expect(target("AirPods", auto: false) == nil, "manual pick sticks")
    expect(target("AirPods", auto: false, builtIn: true) == nil, "manual pick sticks with built-in on")
    expect(target("DJI Mic") == nil, "already on DJI")
    expect(target("AirPods", inputs: [mac, "AirPods"]) == nil, "no DJI, built-in off → macOS behavior")
    expect(target("AirPods", inputs: [mac, "AirPods"], builtIn: true) == mac, "no DJI, built-in on → built-in")
    expect(target(mac, inputs: [mac, "AirPods"], builtIn: true) == nil, "already on built-in")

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
    print("Output: \(guardian.currentOutput)")
    print("Input: \(CoreAudioHW.name(CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultInputDevice)))")
    print("Output devices: \(CoreAudioHW.outputs().map(\.name).joined(separator: " / "))")
    print("Mic only: \(guardian.micOnly.sorted().joined(separator: " / "))")
    exit(0)
}

let args = CommandLine.arguments
if args.contains("--check") { runChecks() }
if args.contains("--dump") { runDump() }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
